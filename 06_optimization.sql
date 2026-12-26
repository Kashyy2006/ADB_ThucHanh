-- FitLife Hub - TV2 - Nhiem vu W2 (Step 2.2, 2.3 & Step 5)
-- File: 06_optimization.sql
-- Chay sau khi da cai 01_schema.sql, 02_constraints .sql, 03_seed.sql, 04_procedures.sql
-- Muc tieu: tao cac Nonclustered Index can thiet, giam bot pham vi quet cua mot so trigger nang,
-- va tao them 1 bang tong hop (Extract table) cho bao cao doanh thu thang.

SET NOCOUNT ON;
GO

-- ============================================================
-- PHAN 1: TAO NONCLUSTERED INDEX (Step 2.3 - Wish-list)
-- ============================================================

-- 1. HOA_DON: ho tro tra goi theo hoi vien va tinh chi tieu 12 thang xet hang
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_HOA_DON_MaHV' AND object_id = OBJECT_ID('dbo.HOA_DON'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_HOA_DON_MaHV
    ON dbo.HOA_DON (MaHV, TrangThaiHD, ThanhToanLuc)
    INCLUDE (GiamGia);
END;
GO

-- 2. HOA_DON: ho tro bao cao doanh thu theo chi nhanh va thoi gian (T08)
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_HOA_DON_DoanhThu' AND object_id = OBJECT_ID('dbo.HOA_DON'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_HOA_DON_DoanhThu
    ON dbo.HOA_DON (MaCN, TrangThaiHD, ThanhToanLuc)
    INCLUDE (GiamGia);
END;
GO

-- 3. GIAO_DICH_THANH_TOAN: tim nhanh giao dich thanh cong theo hoa don
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_GDTT_MaHD' AND object_id = OBJECT_ID('dbo.GIAO_DICH_THANH_TOAN'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_GDTT_MaHD
    ON dbo.GIAO_DICH_THANH_TOAN (MaHD, TrangThaiGD)
    INCLUDE (SoTien);
END;
GO

-- 4. GOI_DA_MUA: index cho khoa ngoai (MaHD, SoDong) de join voi CHI_TIET_HOA_DON
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_GOI_DA_MUA_HoaDon' AND object_id = OBJECT_ID('dbo.GOI_DA_MUA'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_GOI_DA_MUA_HoaDon
    ON dbo.GOI_DA_MUA (MaHD, SoDong);
END;
GO

-- 5. LICH_PT: dem nhanh so buoi PT da dat theo MaGoiMua
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_LICH_PT_MaGoiMua' AND object_id = OBJECT_ID('dbo.LICH_PT'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_LICH_PT_MaGoiMua
    ON dbo.LICH_PT (MaGoiMua, TrangThaiPT);
END;
GO

-- 6. LICH_PT: kiem tra trung lich cua HLV theo khung gio (T05)
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_LICH_PT_HLV_Gio' AND object_id = OBJECT_ID('dbo.LICH_PT'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_LICH_PT_HLV_Gio
    ON dbo.LICH_PT (MaNVHLV, BatDau, KetThuc)
    INCLUDE (TrangThaiPT);
END;
GO

-- 7. CHECK_IN_TU_DO: index cho FK MaGoiMua de dem luot tap tu do trong v_RB_LuotGoi
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_CHECK_IN_TU_DO_MaGoiMua' AND object_id = OBJECT_ID('dbo.CHECK_IN_TU_DO'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_CHECK_IN_TU_DO_MaGoiMua
    ON dbo.CHECK_IN_TU_DO (MaGoiMua);
END;
GO

-- 8. CHECK_IN_PT: index cho FK MaLichPT de kiem tra lich da check-in chua
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_CHECK_IN_PT_MaLichPT' AND object_id = OBJECT_ID('dbo.CHECK_IN_PT'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_CHECK_IN_PT_MaLichPT
    ON dbo.CHECK_IN_PT (MaLichPT);
END;
GO

-- 9. SU_DUNG_DICH_VU: index cho FK MaGoiMua de cong luot da tru
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_SU_DUNG_DV_MaGoiMua' AND object_id = OBJECT_ID('dbo.SU_DUNG_DICH_VU'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_SU_DUNG_DV_MaGoiMua
    ON dbo.SU_DUNG_DICH_VU (MaGoiMua)
    INCLUDE (SoLuotTru);
END;
GO

-- 10. LUOT_CHECK_IN: ho tro xem luot vao/ra theo chi nhanh va thoi gian
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_LUOT_CHECK_IN_CN_Gio' AND object_id = OBJECT_ID('dbo.LUOT_CHECK_IN'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_LUOT_CHECK_IN_CN_Gio
    ON dbo.LUOT_CHECK_IN (MaCN, GioVao, GioRa)
    INCLUDE (MaHV);
END;
GO


-- ============================================================
-- PHAN 2: TOI UU PHAM VI KIEM TRA CUA MOT SO TRIGGER NANG
-- ============================================================

-- Y tuong:
-- Trong 02_constraints .sql, moi lan sua/them 1 dong la trigger goi lai thu tuc kiem tra toan bang.
-- Minh sua nhe lai 2 cho hay chay nhat (hoa don va check-in/check-out) de chi kiem tra dung MaHD
-- dang thao tac va bo qua kiem tra quyen goi khi chi update GioRa luc check-out.

-- 2.1. Them tham so tuy chon @MaHD cho usp_RB_KiemHoaDon
-- Neu truyen @MaHD thi chi check dung hoa don do; neu de NULL (nhu luc postcheck) thi check het bang.
CREATE OR ALTER PROCEDURE dbo.usp_RB_KiemHoaDon
    @MaHD bigint = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT 1
        FROM dbo.v_RB_TienHoaDon
        WHERE (@MaHD IS NULL OR MaHD = @MaHD)
          AND TrangThaiHD = N'DA_THANH_TOAN'
          AND GiamGia > TongTruocGiam
    )
        THROW 51045, N'RB-45: Giảm giá lớn hơn tổng tiền trước giảm.', 1;

    IF EXISTS (
        SELECT 1
        FROM dbo.GIAO_DICH_THANH_TOAN g
        JOIN dbo.v_RB_TienHoaDon h ON h.MaHD = g.MaHD
        WHERE (@MaHD IS NULL OR g.MaHD = @MaHD)
          AND g.TrangThaiGD = N'THANH_CONG'
          AND (g.SoTien <> h.ThucTra OR h.TrangThaiHD = N'DA_HUY')
    )
        THROW 51046, N'RB-46: Khoản thu thành công sai số tiền hoặc hóa đơn đã hủy.', 1;

    IF EXISTS (
        SELECT 1
        FROM dbo.v_RB_DoanhThu h
        WHERE (@MaHD IS NULL OR h.MaHD = @MaHD)
          AND NOT EXISTS (
              SELECT 1
              FROM dbo.GIAO_DICH_THANH_TOAN g
              WHERE g.MaHD = h.MaHD AND g.TrangThaiGD = N'THANH_CONG'
          )
    )
        THROW 51049, N'RB-49: Hóa đơn đã thanh toán thiếu xác nhận thu.', 1;

    IF EXISTS (
        SELECT 1
        FROM dbo.GIAO_DICH_THANH_TOAN g
        WHERE (@MaHD IS NULL OR g.MaHD = @MaHD)
          AND NOT EXISTS (
              SELECT 1
              FROM dbo.CHI_TIET_HOA_DON c
              WHERE c.MaHD = g.MaHD
          )
    )
        THROW 51054, N'RB-54: Hóa đơn đưa vào thanh toán phải có chi tiết.', 1;

    -- Tinh phan bo giam gia (RB-80): neu co @MaHD thi chi tinh tren hoa don do cho nhe
    IF @MaHD IS NOT NULL
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM dbo.HOA_DON h
            WHERE h.MaHD = @MaHD AND h.TrangThaiHD = N'DA_THANH_TOAN'
        )
        BEGIN
            ;WITH dong AS (
                SELECT c.MaHD, c.SoDong,
                       CONVERT(decimal(38,0), c.SoLuong * c.DonGia * 100) AS tien,
                       CONVERT(decimal(38,0), h.GiamGia * 100) AS giam,
                       c.GiamGiaPB
                FROM dbo.CHI_TIET_HOA_DON c
                JOIN dbo.HOA_DON h ON h.MaHD = c.MaHD
                WHERE c.MaHD = @MaHD
            ), tong AS (
                SELECT *, SUM(tien) OVER() AS tong FROM dong
            ), chia AS (
                SELECT *, tien * giam AS tu, COALESCE(tien * giam % NULLIF(tong, 0), 0) AS du
                FROM tong WHERE giam <= tong
            ), san AS (
                SELECT *, CONVERT(decimal(38,0), COALESCE((tu - du) / NULLIF(tong, 0), 0)) AS xu
                FROM chia
            ), xephang AS (
                SELECT *, giam - SUM(xu) OVER() AS con,
                       ROW_NUMBER() OVER(ORDER BY du DESC, SoDong) AS stt
                FROM san
            )
            SELECT TOP 1 1 AS Loi
            INTO #check_pb
            FROM xephang
            WHERE GiamGiaPB <> CAST(CAST(xu + CASE WHEN stt <= con THEN 1 ELSE 0 END AS decimal(16,0))
                                    * CAST(0.01 AS decimal(3,2)) AS decimal(16,2));

            IF EXISTS (SELECT 1 FROM #check_pb)
                THROW 51080, N'RB-80: Phân bổ sai tỷ trọng. Xem v_RB_PhanBo trước khi chốt.', 1;
        END;
    END
    ELSE
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM dbo.v_RB_PhanBo p
            JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD = p.MaHD AND c.SoDong = p.SoDong
            JOIN dbo.HOA_DON h ON h.MaHD = p.MaHD
            WHERE h.TrangThaiHD = N'DA_THANH_TOAN' AND c.GiamGiaPB <> p.GiamGiaDung
        )
            THROW 51080, N'RB-80: Phân bổ sai tỷ trọng. Xem v_RB_PhanBo trước khi chốt.', 1;
    END;
END;
GO

-- 2.2. Cap nhat trigger TR_RB_HOA_DON: truyen @MaHD khi thao tac 1 hoa don
CREATE OR ALTER TRIGGER dbo.TR_RB_HOA_DON
ON dbo.HOA_DON
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

    IF EXISTS (
        SELECT 1
        FROM inserted i
        LEFT JOIN deleted d ON d.MaHD = i.MaHD
        WHERE (d.MaHD IS NULL AND i.TrangThaiHD <> N'CHO_THANH_TOAN')
           OR (d.TrangThaiHD = N'DA_HUY' AND i.TrangThaiHD <> d.TrangThaiHD)
    )
        THROW 51048, N'QT-07: Mở hóa đơn ở trạng thái chờ; hóa đơn đã hủy đã kết thúc.', 1;

    IF EXISTS (
        SELECT MaHD, MaHV, MaCN, MaNVLap, NgayLap, TrangThaiHD, GiamGia, ThanhToanLuc
        FROM deleted
        WHERE TrangThaiHD = N'DA_THANH_TOAN'
        EXCEPT
        SELECT MaHD, MaHV, MaCN, MaNVLap, NgayLap, TrangThaiHD, GiamGia, ThanhToanLuc
        FROM inserted
    )
        THROW 51051, N'RB-51: Không được sửa hoặc xóa hóa đơn đã thanh toán.', 1;

    SELECT i.MaHD, i.MaHV, i.MaCN,
           CONVERT(date, SWITCHOFFSET(i.ThanhToanLuc, '+07:00')) AS NgayMua,
           i.ThanhToanLuc
    INTO #rb_chot
    FROM inserted i
    LEFT JOIN deleted d ON d.MaHD = i.MaHD
    WHERE i.TrangThaiHD = N'DA_THANH_TOAN'
      AND (d.MaHD IS NULL OR d.TrangThaiHD <> i.TrangThaiHD);

    -- Chi kiem hoa don dang thao tac neu chi co 1 MaHD
    DECLARE @SoHD int, @MaHD bigint;
    SELECT @SoHD = COUNT(DISTINCT MaHD), @MaHD = MIN(MaHD)
    FROM (SELECT MaHD FROM inserted UNION SELECT MaHD FROM deleted) t;

    IF @SoHD = 1
        EXEC dbo.usp_RB_KiemHoaDon @MaHD = @MaHD;
    ELSE
        EXEC dbo.usp_RB_KiemHoaDon;

    IF EXISTS (SELECT 1 FROM #rb_chot)
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM #rb_chot h
            JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD = h.MaHD
            LEFT JOIN dbo.KINH_DOANH_SAN_PHAM k ON k.MaCN = h.MaCN AND k.MaSP = c.MaSP
            WHERE c.MaSP IS NOT NULL AND (k.MaSP IS NULL OR k.TrangThaiSP <> N'DANG_KINH_DOANH')
        )
            THROW 51039, N'RB-39: Sản phẩm không được phép bán tại chi nhánh vào lúc xác nhận.', 1;

        IF EXISTS (
            SELECT 1
            FROM #rb_chot h
            JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD = h.MaHD
            JOIN dbo.GOI_DICH_VU g ON g.MaGoi = c.MaGoi
            WHERE NOT EXISTS (
                SELECT 1
                FROM dbo.CHI_NHANH_DICH_VU d
                WHERE d.MaCN = h.MaCN AND d.MaDV = g.MaDV AND d.TrangThaiCungCap = N'DANG_CUNG_CAP'
            )
        )
            THROW 51015, N'QT-03: Chi nhánh bán chưa cung cấp dịch vụ của gói.', 1;

        SELECT h.MaCN, c.MaSP, SUM(CONVERT(bigint, c.SoLuong)) AS CanXuat
        INTO #rb_xuat
        FROM #rb_chot h
        JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD = h.MaHD
        WHERE c.MaSP IS NOT NULL
        GROUP BY h.MaCN, c.MaSP;

        DECLARE @SoMatHang bigint = (SELECT COUNT_BIG(*) FROM #rb_xuat);

        UPDATE k
        SET SoLuongTon = k.SoLuongTon - x.CanXuat,
            CapNhatLuc = SYSDATETIMEOFFSET()
        FROM dbo.TON_KHO k
        JOIN #rb_xuat x ON x.MaCN = k.MaCN AND x.MaSP = k.MaSP
        WHERE k.SoLuongTon >= x.CanXuat;

        IF ROWCOUNT_BIG() <> @SoMatHang
            THROW 51041, N'RB-41: Thiếu dòng tồn kho hoặc không đủ số lượng bán.', 1;

        DECLARE @MaCuoi bigint = (SELECT COALESCE(MAX(MaGoiMua), 0) FROM dbo.GOI_DA_MUA WITH (UPDLOCK, HOLDLOCK));
        ;WITH goi AS (
            SELECT c.MaHD, c.SoDong, c.SoLuong,
                   COALESCE(c.NgayBatDauYeuCau, h.NgayMua) AS NgayMua,
                   g.ThoiHan, g.SoLuotQD, 1 AS stt
            FROM #rb_chot h
            JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD = h.MaHD
            JOIN dbo.GOI_DICH_VU g ON g.MaGoi = c.MaGoi
            UNION ALL
            SELECT MaHD, SoDong, SoLuong, NgayMua, ThoiHan, SoLuotQD, stt + 1
            FROM goi
            WHERE stt < SoLuong
        )
        INSERT dbo.GOI_DA_MUA(MaGoiMua, MaHD, SoDong, BatDauHL, HetHL, SoLuotMua)
        SELECT @MaCuoi + ROW_NUMBER() OVER(ORDER BY MaHD, SoDong, stt),
               MaHD, SoDong, NgayMua, DATEADD(day, ThoiHan, NgayMua), SoLuotQD
        FROM goi
        OPTION (MAXRECURSION 0);

        INSERT dbo.GIAO_DICH_DIEM(MaHD, SoDiemCong, ThoiDiemGhiNhan)
        SELECT h.MaHD, CONVERT(bigint, ((t.ThucTra - t.ThucTra % 100000) / 100000)), h.ThanhToanLuc
        FROM #rb_chot h
        JOIN dbo.v_RB_TienHoaDon t ON h.MaHD = t.MaHD;

        DECLARE @hv bigint, @luc datetimeoffset(7);
        DECLARE ky CURSOR LOCAL FAST_FORWARD FOR
            SELECT DISTINCT MaHV, ThanhToanLuc FROM #rb_chot ORDER BY ThanhToanLuc, MaHV;
        OPEN ky;
        FETCH NEXT FROM ky INTO @hv, @luc;
        WHILE @@FETCH_STATUS = 0
        BEGIN
            EXEC dbo.usp_RaSoatHang @Luc = @luc, @MaHV = @hv;
            FETCH NEXT FROM ky INTO @hv, @luc;
        END;
        CLOSE ky;
        DEALLOCATE ky;
    END;

    EXEC dbo.usp_RB_KiemCapGoi;
    EXEC dbo.usp_RB_KiemDiem;
    EXEC dbo.usp_RB_KiemHang;
END;
GO

-- 2.3. Cap nhat trigger TR_RB_CHI_TIET_HOA_DON: neu chi dong vao 1 hoa don thi truyen @MaHD
CREATE OR ALTER TRIGGER dbo.TR_RB_CHI_TIET_HOA_DON
ON dbo.CHI_TIET_HOA_DON
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

    IF EXISTS (
        SELECT 1
        FROM (SELECT MaHD FROM inserted UNION SELECT MaHD FROM deleted) x
        JOIN dbo.HOA_DON h ON h.MaHD = x.MaHD
        WHERE h.TrangThaiHD = N'DA_THANH_TOAN'
    )
        THROW 51051, N'RB-51: Chi tiết hóa đơn đã chốt.', 1;

    IF EXISTS (
        SELECT 1
        FROM inserted i
        LEFT JOIN deleted d ON d.MaHD = i.MaHD AND d.SoDong = i.SoDong
        JOIN dbo.HOA_DON h ON h.MaHD = i.MaHD
        LEFT JOIN dbo.GOI_DICH_VU g ON g.MaGoi = i.MaGoi
        LEFT JOIN dbo.KINH_DOANH_SAN_PHAM k ON k.MaCN = h.MaCN AND k.MaSP = i.MaSP
        WHERE (d.MaHD IS NULL OR EXISTS (SELECT i.MaSP, i.MaGoi, i.DonGia EXCEPT SELECT d.MaSP, d.MaGoi, d.DonGia))
          AND ((i.MaSP IS NOT NULL AND k.TrangThaiSP <> N'DANG_KINH_DOANH')
               OR COALESCE(g.Gia, k.Gia) IS NULL
               OR i.DonGia <> COALESCE(g.Gia, k.Gia))
    )
        THROW 51007, N'RB-07: Đơn giá phải khớp giá bán tại chi nhánh khi ghi dòng.', 1;

    -- Neu tat ca dong vua them/sua thuoc 1 hoa don thi chi kiem hoa don do
    DECLARE @SoHD int, @MaHD bigint;
    SELECT @SoHD = COUNT(DISTINCT MaHD), @MaHD = MIN(MaHD)
    FROM (SELECT MaHD FROM inserted UNION SELECT MaHD FROM deleted) t;

    IF @SoHD = 1
        EXEC dbo.usp_RB_KiemHoaDon @MaHD = @MaHD;
    ELSE
        EXEC dbo.usp_RB_KiemHoaDon;
END;
GO

-- 2.4. Cap nhat trigger TR_RB_GIAO_DICH_THANH_TOAN: truyen @MaHD khi tac dong 1 hoa don
CREATE OR ALTER TRIGGER dbo.TR_RB_GIAO_DICH_THANH_TOAN
ON dbo.GIAO_DICH_THANH_TOAN
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

    IF EXISTS (
        SELECT d.MaGD, d.MaHD, d.HinhThuc, d.TrangThaiGD, d.SoTien, d.MaThamChieu
        FROM deleted d
        JOIN dbo.HOA_DON h ON h.MaHD = d.MaHD
        WHERE d.TrangThaiGD = N'THANH_CONG' AND h.TrangThaiHD = N'DA_THANH_TOAN'
        EXCEPT
        SELECT MaGD, MaHD, HinhThuc, TrangThaiGD, SoTien, MaThamChieu FROM inserted
    )
        THROW 51049, N'RB-49/51: Không thể thay đổi xác nhận thu đã chốt.', 1;

    DECLARE @SoHD int, @MaHD bigint;
    SELECT @SoHD = COUNT(DISTINCT MaHD), @MaHD = MIN(MaHD)
    FROM (SELECT MaHD FROM inserted UNION SELECT MaHD FROM deleted) t;

    IF @SoHD = 1
        EXEC dbo.usp_RB_KiemHoaDon @MaHD = @MaHD;
    ELSE
        EXEC dbo.usp_RB_KiemHoaDon;
END;
GO

-- 2.5. Cap nhat trigger TR_RB_LUOT_CHECK_IN:
-- Luc check-out chi update GioRa (khong doi MaHV, MaCN, GioVao) thi khong can goi usp_RB_KiemQuyen.
-- Con luc insert moi vao LUOT_CHECK_IN thi bang con CHECK_IN_TU_DO/CHECK_IN_PT chua co dong,
-- trigger tren 2 bang con se kiem tra ngay sau do.
CREATE OR ALTER TRIGGER dbo.TR_RB_LUOT_CHECK_IN
ON dbo.LUOT_CHECK_IN
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

    -- Neu la UPDATE ma chi sua GioRa (hoac ThietBi) thi bo qua kiem tra toan bang
    IF EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted)
       AND NOT UPDATE(MaCheckIn) AND NOT UPDATE(MaHV) AND NOT UPDATE(MaCN) AND NOT UPDATE(GioVao)
    BEGIN
        RETURN;
    END;

    -- Neu chi INSERT dong cha moi va chua co dong con nao tham chieu toi no thi doi trigger bang con kiem
    IF EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted)
       AND NOT EXISTS (SELECT 1 FROM inserted i JOIN dbo.CHECK_IN_TU_DO f ON f.MaCheckIn = i.MaCheckIn)
       AND NOT EXISTS (SELECT 1 FROM inserted i JOIN dbo.CHECK_IN_PT p ON p.MaCheckIn = i.MaCheckIn)
    BEGIN
        RETURN;
    END;

    EXEC dbo.usp_RB_KiemQuyen;
END;
GO


-- ============================================================
-- PHAN 3: STEP 5.6 - BANG TONG HOP DOANH THU THANG (EXTRACT TABLE)
-- ============================================================

-- Tao bang luu san doanh thu theo thang va chi nhanh de quan ly xem nhanh,
-- tranh phai join HOA_DON voi CHI_TIET_HOA_DON lien tuc cho bao cao dinh ky.
IF OBJECT_ID('dbo.TK_DOANH_THU_THANG', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.TK_DOANH_THU_THANG (
        Nam int NOT NULL,
        Thang int NOT NULL,
        MaCN bigint NOT NULL,
        SoHoaDon int NOT NULL,
        TongTruocGiam numeric(18,2) NOT NULL,
        TongGiamGia numeric(18,2) NOT NULL,
        DoanhThuThuc numeric(18,2) NOT NULL,
        CapNhatLuc datetimeoffset(0) NOT NULL DEFAULT SYSDATETIMEOFFSET(),
        PRIMARY KEY (Nam, Thang, MaCN),
        FOREIGN KEY (MaCN) REFERENCES dbo.CHI_NHANH (MaCN)
    );
END;
GO

-- Thu tuc lam moi bang tong hop doanh thu (co the chay cuoi ngay hoac cuoi thang)
CREATE OR ALTER PROCEDURE dbo.usp_TV2_CapNhatDoanhThuThang
AS
BEGIN
    SET NOCOUNT ON;

    BEGIN TRAN;
    DELETE FROM dbo.TK_DOANH_THU_THANG;

    INSERT INTO dbo.TK_DOANH_THU_THANG
        (Nam, Thang, MaCN, SoHoaDon, TongTruocGiam, TongGiamGia, DoanhThuThuc, CapNhatLuc)
    SELECT
        YEAR(SWITCHOFFSET(ThanhToanLuc, '+07:00')) AS Nam,
        MONTH(SWITCHOFFSET(ThanhToanLuc, '+07:00')) AS Thang,
        MaCN,
        COUNT(*) AS SoHoaDon,
        SUM(TongTruocGiam) AS TongTruocGiam,
        SUM(GiamGia) AS TongGiamGia,
        SUM(ThucTra) AS DoanhThuThuc,
        SYSDATETIMEOFFSET()
    FROM dbo.v_RB_DoanhThu
    GROUP BY
        YEAR(SWITCHOFFSET(ThanhToanLuc, '+07:00')),
        MONTH(SWITCHOFFSET(ThanhToanLuc, '+07:00')),
        MaCN;

    COMMIT;
END;
GO

-- Chay nap du lieu ban dau cho bang tong hop
EXEC dbo.usp_TV2_CapNhatDoanhThuThang;
GO
