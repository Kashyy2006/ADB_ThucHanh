/*
FitLife Hub - Nhom 02 - Nhiem vu W4 (Step 6: Monitor and Tune / Benchmark da quy mo)
File: 08_benchmark.sql
Chay doc lap trong SSMS hoac qua tools/run_benchmark_w4.ps1 sau khi da cai:
  - PA0 (Baseline): 01_schema.sql -> 02_constraints .sql -> 03_seed.sql -> 04_procedures.sql
  - PA1 (Index-only): PA0 + Phan 1 (10 Nonclustered Index) cua 06_optimization.sql
  - PA2 (Full optimization): PA0 + toan bo 06_optimization.sql (co the chay tiep sau 07_views_security.sql)

Nguyen tac do:
  1. Moi giao tac T01-T08 (+ T08b, W_REFRESH o PA2) dung fixture rieng (MaHV/MaHD/MaGD = 900000001)
     ngoai vung do va ROLLBACK sau khi do de giu nguyen 100% du lieu goc.
  2. Khung gio dat lich PT cua T05 dung 2025-12-29 08:00-09:00 (+07:00), nam sau ngay lich PT
     lon nhat cua 03_seed.sql (2025-12-27), dam bao khong trung lich HLV o ca SMALL, MEDIUM, LARGE.
  3. Bat Include Actual Execution Plan (Ctrl+M) trong SSMS neu muon xem truc quan plan tung lenh.
  4. Khong dung DBCC DROPCLEANBUFFERS trong luot do warm cache; runner thuc hien 1 luot warm-up
     va 3 luot do chinh thuc cho moi giao tac.
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;

IF @@TRANCOUNT <> 0
    THROW 51999, N'Hãy đóng toàn bộ transaction trước khi chạy 08_benchmark.sql.', 1;
GO

-- ============================================================
-- PHAN 1: THONG TIN MOI TRUONG, CAU HINH PA & DUNG LUONG LUU TRU
-- ============================================================
PRINT N'=== PHAN 1: CAU HINH HE THONG & DISK STORAGE ===';

DECLARE @SoHV bigint = (SELECT COUNT_BIG(*) FROM dbo.HOI_VIEN);
DECLARE @QuyMo varchar(20) = CASE @SoHV
    WHEN 120 THEN 'SMALL'
    WHEN 600 THEN 'MEDIUM'
    WHEN 2400 THEN 'LARGE'
    ELSE CONCAT('CUSTOM_', @SoHV)
END;

DECLARE @SoIndexW2 int = (
    SELECT COUNT(*)
    FROM sys.indexes
    WHERE name IN (
        N'IX_HOA_DON_MaHV', N'IX_HOA_DON_DoanhThu', N'IX_GDTT_MaHD',
        N'IX_GOI_DA_MUA_HoaDon', N'IX_LICH_PT_MaGoiMua', N'IX_LICH_PT_HLV_Gio',
        N'IX_CHECK_IN_TU_DO_MaGoiMua', N'IX_CHECK_IN_PT_MaLichPT',
        N'IX_SU_DUNG_DV_MaGoiMua', N'IX_LUOT_CHECK_IN_CN_Gio'
    )
);

DECLARE @CoToiUuTrigger bit = CASE WHEN EXISTS (
    SELECT 1 FROM sys.parameters
    WHERE object_id = OBJECT_ID(N'dbo.usp_RB_KiemHoaDon') AND name = N'@MaHD'
) THEN 1 ELSE 0 END;

DECLARE @CoExtractTable bit = CASE WHEN OBJECT_ID(N'dbo.TK_DOANH_THU_THANG', N'U') IS NOT NULL THEN 1 ELSE 0 END;

DECLARE @PhuongAn varchar(30) = CASE
    WHEN @SoIndexW2 = 0 AND @CoToiUuTrigger = 0 AND @CoExtractTable = 0 THEN 'PA0_BASELINE'
    WHEN @SoIndexW2 = 10 AND @CoToiUuTrigger = 0 AND @CoExtractTable = 0 THEN 'PA1_INDEX_ONLY'
    WHEN @SoIndexW2 = 10 AND @CoToiUuTrigger = 1 AND @CoExtractTable = 1 THEN 'PA2_FULL_OPT'
    ELSE 'CUSTOM_CONFIG'
END;

SELECT
    DB_NAME() AS DatabaseName,
    @QuyMo AS QuyMo,
    @PhuongAn AS PhuongAn,
    @SoHV AS SoHoiVien,
    @SoIndexW2 AS SoIndexW2,
    @CoToiUuTrigger AS CoToiUuTrigger,
    @CoExtractTable AS CoExtractTable,
    CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(128)) AS SqlVersion,
    CAST(SERVERPROPERTY('Edition') AS nvarchar(128)) AS SqlEdition;

;WITH ps AS (
    SELECT
        t.object_id,
        t.name AS TenBang,
        MAX(CASE WHEN p.index_id IN (0, 1) THEN p.row_count ELSE 0 END) AS SoDong,
        SUM(CASE WHEN p.index_id IN (0, 1) THEN p.used_page_count ELSE 0 END) * 8 AS DataKB,
        SUM(CASE WHEN p.index_id > 1 THEN p.used_page_count ELSE 0 END) * 8 AS IndexKB,
        SUM(p.reserved_page_count - p.used_page_count) * 8 AS UnusedKB,
        SUM(p.reserved_page_count) * 8 AS ReservedKB
    FROM sys.tables t
    JOIN sys.dm_db_partition_stats p ON p.object_id = t.object_id
    WHERE t.schema_id = SCHEMA_ID(N'dbo')
    GROUP BY t.object_id, t.name
), ix AS (
    SELECT object_id, COUNT(*) AS SoNCI
    FROM sys.indexes
    WHERE index_id > 1 AND is_hypothetical = 0
    GROUP BY object_id
)
SELECT
    ps.TenBang,
    ps.SoDong,
    COALESCE(ix.SoNCI, 0) AS SoNonclusteredIndex,
    ps.DataKB,
    ps.IndexKB,
    ps.UnusedKB,
    ps.ReservedKB
FROM ps
LEFT JOIN ix ON ix.object_id = ps.object_id
ORDER BY ps.ReservedKB DESC, ps.TenBang;

;WITH ps AS (
    SELECT
        t.object_id,
        MAX(CASE WHEN p.index_id IN (0, 1) THEN p.row_count ELSE 0 END) AS SoDong,
        SUM(CASE WHEN p.index_id IN (0, 1) THEN p.used_page_count ELSE 0 END) * 8 AS DataKB,
        SUM(CASE WHEN p.index_id > 1 THEN p.used_page_count ELSE 0 END) * 8 AS IndexKB,
        SUM(p.reserved_page_count - p.used_page_count) * 8 AS UnusedKB,
        SUM(p.reserved_page_count) * 8 AS ReservedKB
    FROM sys.tables t
    JOIN sys.dm_db_partition_stats p ON p.object_id = t.object_id
    WHERE t.schema_id = SCHEMA_ID(N'dbo')
    GROUP BY t.object_id
)
SELECT
    @QuyMo AS QuyMo,
    @PhuongAn AS PhuongAn,
    COUNT(*) AS SoBang,
    SUM(SoDong) AS TongSoDong,
    SUM(DataKB) AS TongDataKB,
    SUM(IndexKB) AS TongIndexKB,
    SUM(UnusedKB) AS TongUnusedKB,
    SUM(ReservedKB) AS TongReservedKB,
    CAST(100.0 * SUM(IndexKB) / NULLIF(SUM(DataKB), 0) AS decimal(8,2)) AS TyLeIndexTrenDataPct
FROM ps;
GO

-- ============================================================
-- PHAN 2: BENCHMARK 8 GIAO TAC CHUAN (T01 - T08)
-- ============================================================

-- BEGIN T01
-- T01 [READ]: Tra cuu ho so va quyen goi hoi vien
BEGIN TRY
    BEGIN TRAN;
    DECLARE @cccd varchar(12) = (SELECT CCCD FROM dbo.HOI_VIEN WHERE MaHV = 1);
    PRINT N'MEASURE T01';
    DECLARE @W4Start datetime2(7) = SYSUTCDATETIME();
    SET STATISTICS IO ON; SET STATISTICS TIME ON;
    EXEC dbo.usp_TV2_TraCuuHoiVien @cccd, '2025-12-15T20:00:00+07:00';
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    SELECT CAST(DATEDIFF_BIG(microsecond, @W4Start, SYSUTCDATETIME()) / 1000.0 AS decimal(18,3)) AS W4_WorkloadMs;
    ROLLBACK;
END TRY BEGIN CATCH
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    IF XACT_STATE() <> 0 ROLLBACK;
    THROW;
END CATCH;
-- END T01
GO

-- BEGIN T02
-- T02 [WRITE]: Dang ky hoi vien moi
BEGIN TRY
    BEGIN TRAN;
    PRINT N'MEASURE T02';
    DECLARE @W4Start datetime2(7) = SYSUTCDATETIME();
    SET STATISTICS IO ON; SET STATISTICS TIME ON;
    EXEC dbo.usp_TV2_DangKyHoiVien 900000001, '999900000001', N'W4 Bench HV', '0900000001', '19900101', '20251216';
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    SELECT CAST(DATEDIFF_BIG(microsecond, @W4Start, SYSUTCDATETIME()) / 1000.0 AS decimal(18,3)) AS W4_WorkloadMs;
    ROLLBACK;
END TRY BEGIN CATCH
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    IF XACT_STATE() <> 0 ROLLBACK;
    THROW;
END CATCH;
-- END T02
GO

-- BEGIN T03
-- T03 [WRITE]: Lap hoa don gom goi Gym va goi PT
BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.usp_TV2_DangKyHoiVien 900000001, '999900000001', N'W4 Bench HV', '0900000001', '19900101', '20251216';
    PRINT N'MEASURE T03';
    DECLARE @W4Start datetime2(7) = SYSUTCDATETIME();
    SET STATISTICS IO ON; SET STATISTICS TIME ON;
    EXEC dbo.usp_TV2_LapHoaDon 900000001, 900000001, 1, 100, '2025-12-16T06:55:00+07:00',
        N'[{"SoDong":1,"MaGoi":1,"SoLuong":1},{"SoDong":2,"MaGoi":4,"SoLuong":1}]';
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    SELECT CAST(DATEDIFF_BIG(microsecond, @W4Start, SYSUTCDATETIME()) / 1000.0 AS decimal(18,3)) AS W4_WorkloadMs;
    ROLLBACK;
END TRY BEGIN CATCH
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    IF XACT_STATE() <> 0 ROLLBACK;
    THROW;
END CATCH;
-- END T03
GO

-- BEGIN T04
-- T04 [WRITE]: Xac nhan thanh toan (chot hoa don, cap goi, cong diem, ra soat hang)
BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.usp_TV2_DangKyHoiVien 900000001, '999900000001', N'W4 Bench HV', '0900000001', '19900101', '20251216';
    EXEC dbo.usp_TV2_LapHoaDon 900000001, 900000001, 1, 100, '2025-12-16T06:55:00+07:00',
        N'[{"SoDong":1,"MaGoi":1,"SoLuong":1},{"SoDong":2,"MaGoi":4,"SoLuong":1}]';
    PRINT N'MEASURE T04';
    DECLARE @W4Start datetime2(7) = SYSUTCDATETIME();
    SET STATISTICS IO ON; SET STATISTICS TIME ON;
    EXEC dbo.usp_TV2_XacNhanThanhToan 900000001, 900000001, N'TIEN_MAT', 2850000, '2025-12-16T07:00:00+07:00';
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    SELECT CAST(DATEDIFF_BIG(microsecond, @W4Start, SYSUTCDATETIME()) / 1000.0 AS decimal(18,3)) AS W4_WorkloadMs;
    ROLLBACK;
END TRY BEGIN CATCH
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    IF XACT_STATE() <> 0 ROLLBACK;
    THROW;
END CATCH;
-- END T04
GO

-- BEGIN T05
-- T05 [WRITE]: Dat lich PT (chon ngay 2025-12-29 > 2025-12-27 de khong trung lich seed o LARGE)
BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.usp_TV2_DangKyHoiVien 900000001, '999900000001', N'W4 Bench HV', '0900000001', '19900101', '20251216';
    EXEC dbo.usp_TV2_LapHoaDon 900000001, 900000001, 1, 100, '2025-12-16T06:55:00+07:00',
        N'[{"SoDong":1,"MaGoi":1,"SoLuong":1},{"SoDong":2,"MaGoi":4,"SoLuong":1}]';
    EXEC dbo.usp_TV2_XacNhanThanhToan 900000001, 900000001, N'TIEN_MAT', 2850000, '2025-12-16T07:00:00+07:00';
    DECLARE @pt bigint = (SELECT MaGoiMua FROM dbo.v_RB_Goi WHERE MaHD = 900000001 AND NhomSuDung = 'PT');
    PRINT N'MEASURE T05';
    DECLARE @W4Start datetime2(7) = SYSUTCDATETIME();
    SET STATISTICS IO ON; SET STATISTICS TIME ON;
    EXEC dbo.usp_TV2_DatLichPT 900000001, 900000001, @pt, 101, 1, '2025-12-29T08:00:00+07:00', '2025-12-29T09:00:00+07:00';
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    SELECT CAST(DATEDIFF_BIG(microsecond, @W4Start, SYSUTCDATETIME()) / 1000.0 AS decimal(18,3)) AS W4_WorkloadMs;
    ROLLBACK;
END TRY BEGIN CATCH
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    IF XACT_STATE() <> 0 ROLLBACK;
    THROW;
END CATCH;
-- END T05
GO

-- BEGIN T06
-- T06 [WRITE]: Check-in tap tu do
BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.usp_TV2_DangKyHoiVien 900000001, '999900000001', N'W4 Bench HV', '0900000001', '19900101', '20251216';
    EXEC dbo.usp_TV2_LapHoaDon 900000001, 900000001, 1, 100, '2025-12-16T06:55:00+07:00',
        N'[{"SoDong":1,"MaGoi":1,"SoLuong":1},{"SoDong":2,"MaGoi":4,"SoLuong":1}]';
    EXEC dbo.usp_TV2_XacNhanThanhToan 900000001, 900000001, N'TIEN_MAT', 2850000, '2025-12-16T07:00:00+07:00';
    DECLARE @gym bigint = (SELECT MaGoiMua FROM dbo.v_RB_Goi WHERE MaHD = 900000001 AND NhomSuDung = 'TU_DO');
    PRINT N'MEASURE T06';
    DECLARE @W4Start datetime2(7) = SYSUTCDATETIME();
    SET STATISTICS IO ON; SET STATISTICS TIME ON;
    EXEC dbo.usp_TV2_CheckIn 900000001, 900000001, 1, '2025-12-17T07:45:00+07:00', N'QR-W4', @gym, NULL;
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    SELECT CAST(DATEDIFF_BIG(microsecond, @W4Start, SYSUTCDATETIME()) / 1000.0 AS decimal(18,3)) AS W4_WorkloadMs;
    ROLLBACK;
END TRY BEGIN CATCH
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    IF XACT_STATE() <> 0 ROLLBACK;
    THROW;
END CATCH;
-- END T06
GO

-- BEGIN T07
-- T07 [WRITE]: Check-out ket thuc buoi tap
BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.usp_TV2_DangKyHoiVien 900000001, '999900000001', N'W4 Bench HV', '0900000001', '19900101', '20251216';
    EXEC dbo.usp_TV2_LapHoaDon 900000001, 900000001, 1, 100, '2025-12-16T06:55:00+07:00',
        N'[{"SoDong":1,"MaGoi":1,"SoLuong":1},{"SoDong":2,"MaGoi":4,"SoLuong":1}]';
    EXEC dbo.usp_TV2_XacNhanThanhToan 900000001, 900000001, N'TIEN_MAT', 2850000, '2025-12-16T07:00:00+07:00';
    DECLARE @gym bigint = (SELECT MaGoiMua FROM dbo.v_RB_Goi WHERE MaHD = 900000001 AND NhomSuDung = 'TU_DO');
    EXEC dbo.usp_TV2_CheckIn 900000001, 900000001, 1, '2025-12-17T07:45:00+07:00', N'QR-W4', @gym, NULL;
    PRINT N'MEASURE T07';
    DECLARE @W4Start datetime2(7) = SYSUTCDATETIME();
    SET STATISTICS IO ON; SET STATISTICS TIME ON;
    EXEC dbo.usp_TV2_CheckOut 900000001, 900000001, 1, '2025-12-17T09:00:00+07:00';
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    SELECT CAST(DATEDIFF_BIG(microsecond, @W4Start, SYSUTCDATETIME()) / 1000.0 AS decimal(18,3)) AS W4_WorkloadMs;
    ROLLBACK;
END TRY BEGIN CATCH
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    IF XACT_STATE() <> 0 ROLLBACK;
    THROW;
END CATCH;
-- END T07
GO

-- BEGIN T08
-- T08 [READ]: Bao cao doanh thu truc tiep tu HOA_DON / CHI_TIET_HOA_DON
BEGIN TRY
    BEGIN TRAN;
    PRINT N'MEASURE T08';
    DECLARE @W4Start datetime2(7) = SYSUTCDATETIME();
    SET STATISTICS IO ON; SET STATISTICS TIME ON;
    EXEC dbo.usp_TV2_DoanhThu 1, '2025-01-01T00:00:00+07:00', '2026-01-01T00:00:00+07:00';
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    SELECT CAST(DATEDIFF_BIG(microsecond, @W4Start, SYSUTCDATETIME()) / 1000.0 AS decimal(18,3)) AS W4_WorkloadMs;
    ROLLBACK;
END TRY BEGIN CATCH
    SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
    IF XACT_STATE() <> 0 ROLLBACK;
    THROW;
END CATCH;
-- END T08
GO

-- ============================================================
-- PHAN 3: BENCHMARK EXTRACT TABLE (T08b & W_REFRESH - PA2)
-- ============================================================

-- BEGIN T08b
-- T08b [READ - PA2]: Bao cao doanh thu nam tu bang tong hop TK_DOANH_THU_THANG (Step 5.6)
IF OBJECT_ID(N'dbo.TK_DOANH_THU_THANG', N'U') IS NOT NULL
BEGIN
    BEGIN TRY
        BEGIN TRAN;
        PRINT N'MEASURE T08b';
        DECLARE @W4Start datetime2(7) = SYSUTCDATETIME();
        SET STATISTICS IO ON; SET STATISTICS TIME ON;
        EXEC sys.sp_executesql N'
            SELECT MaCN,
                   SUM(SoHoaDon) AS SoHoaDon,
                   SUM(DoanhThuThuc) AS DoanhThuVND
            FROM dbo.TK_DOANH_THU_THANG
            WHERE Nam = 2025 AND MaCN = 1
            GROUP BY MaCN;';
        SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
        SELECT CAST(DATEDIFF_BIG(microsecond, @W4Start, SYSUTCDATETIME()) / 1000.0 AS decimal(18,3)) AS W4_WorkloadMs;
        ROLLBACK;
    END TRY BEGIN CATCH
        SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END
ELSE
BEGIN
    PRINT N'SKIP T08b: Chua cai TK_DOANH_THU_THANG (chi ap dung o PA2).';
END;
-- END T08b
GO

-- BEGIN W_REFRESH
-- W_REFRESH [WRITE - PA2]: Chi phi lam moi bang tong hop doanh thu thang (batch dinh ky)
IF OBJECT_ID(N'dbo.usp_TV2_CapNhatDoanhThuThang', N'P') IS NOT NULL
BEGIN
    BEGIN TRY
        BEGIN TRAN;
        PRINT N'MEASURE W_REFRESH';
        DECLARE @W4Start datetime2(7) = SYSUTCDATETIME();
        SET STATISTICS IO ON; SET STATISTICS TIME ON;
        EXEC dbo.usp_TV2_CapNhatDoanhThuThang;
        SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
        SELECT CAST(DATEDIFF_BIG(microsecond, @W4Start, SYSUTCDATETIME()) / 1000.0 AS decimal(18,3)) AS W4_WorkloadMs;
        ROLLBACK;
    END TRY BEGIN CATCH
        SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END
ELSE
BEGIN
    PRINT N'SKIP W_REFRESH: Chua cai usp_TV2_CapNhatDoanhThuThang (chi ap dung o PA2).';
END;
-- END W_REFRESH
GO

-- ============================================================
-- PHAN 4: KIEM TRA SACH FIXTURE SAU BENCHMARK
-- ============================================================
IF EXISTS (SELECT 1 FROM dbo.HOI_VIEN WHERE MaHV = 900000001)
   OR EXISTS (SELECT 1 FROM dbo.HOA_DON WHERE MaHD = 900000001)
    THROW 51998, N'Phat hien du lieu fixture benchmark chua duoc ROLLBACK.', 1;

PRINT N'SUCCESS: 08_benchmark.sql hoan tat an toan, du lieu goc khong bi thay doi.';
GO
