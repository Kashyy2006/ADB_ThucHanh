/*
FitLife Hub - TV3 - Nhiem vu W3 (Step 3: User Views & Step 4: Security Mechanisms)
File: 07_views_security.sql
Moi truong: SQL Server 2016 SP1+ (compatibility >= 130).
Thu tu cai dat:
  01_schema.sql -> "02_constraints .sql" -> 03_seed.sql -> 04_procedures.sql -> 06_optimization.sql -> 07_views_security.sql
Muc tieu:
  1. Thiet ke 20 User Views (dbo.v_UV_*) theo 4 goc nhin nghiep vu: Le tan, Hoi vien, HLV, Quan ly
     (kem 2 view danh muc dung chung phuc vu giao dien App Demo o W5).
  2. Thiet ke 4 Database Role (rl_LeTan, rl_HoiVien, rl_HLV, rl_QuanLy) theo nguyen tac
     Least Privilege + Ownership Chaining: chi doc qua View, ghi qua Stored Procedure,
     chan truy cap truc tiep bang goc.
  3. Tao 4 user kiem thu (WITHOUT LOGIN) va chay 14 ca kiem thu tu dong ALLOW / DENY
     (khong lam bien doi du lieu baseline).
*/
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT ON;
GO

IF OBJECT_ID(N'dbo.usp_TV2_TraCuuHoiVien', N'P') IS NULL
    THROW 51701, N'Can cai 01_schema.sql, 02_constraints .sql, 03_seed.sql va 04_procedures.sql truoc.', 1;
IF OBJECT_ID(N'dbo.TK_DOANH_THU_THANG', N'U') IS NULL
    THROW 51702, N'Can cai 06_optimization.sql truoc khi chay 07_views_security.sql.', 1;
GO

-- ============================================================================
-- PHAN 1: STEP 3 - HE THONG USER VIEWS (dbo.v_UV_*)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1.0. Nhom View danh muc dung chung (phuc vu tra cuu & dropdown App Demo)
-- ----------------------------------------------------------------------------

-- V01: Danh muc chi nhanh, dich vu dang cung cap va goi dich vu
CREATE OR ALTER VIEW dbo.v_UV_DanhMuc_DichVuGoi AS
SELECT
    cn.MaCN,
    cn.TenCN,
    cn.DiaChi,
    cn.GioHoatDong,
    cn.SucChua,
    dv.MaDV,
    dv.TenDV,
    dv.NhomSuDung,
    cndv.TrangThaiCungCap,
    g.MaGoi,
    g.TenGoi,
    g.LoaiGoi,
    g.ThoiHan,
    g.SoLuotQD,
    g.Gia
FROM dbo.CHI_NHANH cn
JOIN dbo.CHI_NHANH_DICH_VU cndv ON cndv.MaCN = cn.MaCN
JOIN dbo.DICH_VU dv ON dv.MaDV = cndv.MaDV
LEFT JOIN dbo.GOI_DICH_VU g ON g.MaDV = dv.MaDV;
GO

-- V02: Danh muc HLV dang cong tac (an SoDT ca nhan, luong va nhan su khong phai HLV)
CREATE OR ALTER VIEW dbo.v_UV_DanhMuc_HLV AS
SELECT
    nv.MaNV AS MaNVHLV,
    nv.HoTen AS TenHLV,
    ct.MaCN AS MaCNHienTai,
    cn.TenCN AS TenCNHienTai,
    dg.SoDanhGia,
    dg.DiemTrungBinh,
    dg.TrangThaiDanhGia
FROM dbo.NHAN_VIEN nv
LEFT JOIN dbo.v_RB_CongTacHienTai ct ON ct.MaNV = nv.MaNV
LEFT JOIN dbo.CHI_NHANH cn ON cn.MaCN = ct.MaCN
LEFT JOIN dbo.v_RB_DanhGiaHLV dg ON dg.MaNV = nv.MaNV
WHERE nv.CoChucNangHLV = 1;
GO

-- ----------------------------------------------------------------------------
-- 1.1. Goc nhin LE TAN (QT-02, QT-03, QT-04, QT-05, QT-06, QT-07)
-- ----------------------------------------------------------------------------

-- V03: Tra cuu nhanh ho so hoi vien, hang hien tai va tong diem Loyalty
CREATE OR ALTER VIEW dbo.v_UV_LeTan_HoiVien AS
SELECT
    hv.MaHV,
    hv.CCCD,
    hv.HoTen,
    hv.SoDT,
    hv.Email,
    hv.GioiTinh,
    hv.NgaySinh,
    hv.NgayDangKy,
    COALESCE(ht.TenHang, N'SILVER') AS HangHienTai,
    COALESCE(ht.ChiTieu12ThLucXet, 0) AS ChiTieu12ThLucXet,
    diem.TongDiemLoyalty
FROM dbo.HOI_VIEN hv
LEFT JOIN dbo.v_RB_HangHienTai ht ON ht.MaHV = hv.MaHV
OUTER APPLY (
    SELECT COALESCE(SUM(CONVERT(bigint, d.SoDiemCong)), 0) AS TongDiemLoyalty
    FROM dbo.HOA_DON h
    JOIN dbo.GIAO_DICH_DIEM d ON d.MaHD = h.MaHD
    WHERE h.MaHV = hv.MaHV
      AND h.TrangThaiHD = N'DA_THANH_TOAN'
) diem;
GO

-- V04: Tra cuu goi da mua, hieu luc va so buoi/luot con lai cua hoi vien
CREATE OR ALTER VIEW dbo.v_UV_LeTan_GoiHieuLuc AS
SELECT
    g.MaGoiMua,
    g.MaHD,
    g.SoDong,
    g.MaHV,
    hv.HoTen AS TenHoiVien,
    hv.CCCD,
    g.MaGoi,
    gdv.TenGoi,
    g.MaDV,
    dv.TenDV,
    g.NhomSuDung,
    g.LoaiGoi,
    g.BatDauHL,
    g.HetHL,
    g.SoLuotMua,
    l.SoBuoiPT,
    l.SoLuotDaTru,
    CASE
        WHEN g.SoLuotMua IS NULL THEN NULL
        ELSE g.SoLuotMua - l.SoBuoiPT - l.SoLuotDaTru
    END AS SoLuotCon,
    g.ThanhToanLuc
FROM dbo.v_RB_Goi g
JOIN dbo.v_RB_LuotGoi l ON l.MaGoiMua = g.MaGoiMua
JOIN dbo.HOI_VIEN hv ON hv.MaHV = g.MaHV
JOIN dbo.GOI_DICH_VU gdv ON gdv.MaGoi = g.MaGoi
JOIN dbo.DICH_VU dv ON dv.MaDV = g.MaDV
WHERE g.TrangThaiHD = N'DA_THANH_TOAN';
GO

-- V05: Danh sach luot check-in dang mo tai cac chi nhanh (chua check-out)
CREATE OR ALTER VIEW dbo.v_UV_LeTan_CheckInDangMo AS
SELECT
    ci.MaCheckIn,
    ci.MaHV,
    hv.HoTen AS TenHoiVien,
    hv.SoDT,
    ci.MaCN,
    cn.TenCN,
    ci.GioVao,
    ci.ThietBi,
    CASE
        WHEN ctd.MaCheckIn IS NOT NULL THEN N'TU_DO'
        WHEN cpt.MaCheckIn IS NOT NULL THEN N'PT'
        ELSE N'KHAC'
    END AS LoaiCheckIn,
    ctd.MaGoiMua,
    cpt.MaLichPT
FROM dbo.LUOT_CHECK_IN ci
JOIN dbo.HOI_VIEN hv ON hv.MaHV = ci.MaHV
JOIN dbo.CHI_NHANH cn ON cn.MaCN = ci.MaCN
LEFT JOIN dbo.CHECK_IN_TU_DO ctd ON ctd.MaCheckIn = ci.MaCheckIn
LEFT JOIN dbo.CHECK_IN_PT cpt ON cpt.MaCheckIn = ci.MaCheckIn
WHERE ci.GioRa IS NULL;
GO

-- V06: Danh sach lich PT phuc vu quay le tan (dat, huy, hoan thanh, check-in PT)
CREATE OR ALTER VIEW dbo.v_UV_LeTan_LichPT AS
SELECT
    p.MaLichPT,
    p.MaGoiMua,
    g.MaHV,
    hv.HoTen AS TenHoiVien,
    hv.SoDT AS SoDTHoiVien,
    p.MaNVHLV,
    hlv.HoTen AS TenHLV,
    p.MaCNDienRa,
    cn.TenCN,
    p.BatDau,
    p.KetThuc,
    p.TrangThaiPT,
    CASE WHEN cpt.MaCheckIn IS NOT NULL THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END AS DaCheckInPT
FROM dbo.LICH_PT p
JOIN dbo.v_RB_Goi g ON g.MaGoiMua = p.MaGoiMua
JOIN dbo.HOI_VIEN hv ON hv.MaHV = g.MaHV
JOIN dbo.NHAN_VIEN hlv ON hlv.MaNV = p.MaNVHLV
JOIN dbo.CHI_NHANH cn ON cn.MaCN = p.MaCNDienRa
LEFT JOIN dbo.CHECK_IN_PT cpt ON cpt.MaLichPT = p.MaLichPT;
GO

-- V07: Danh muc gia ban va ton kho san pham theo chi nhanh
CREATE OR ALTER VIEW dbo.v_UV_LeTan_TonKhoGiaBan AS
SELECT
    kd.MaCN,
    cn.TenCN,
    kd.MaSP,
    sp.TenSP,
    sp.LoaiSP,
    kd.Gia,
    kd.TrangThaiSP,
    COALESCE(tk.SoLuongTon, 0) AS SoLuongTon,
    tk.CapNhatLuc
FROM dbo.KINH_DOANH_SAN_PHAM kd
JOIN dbo.CHI_NHANH cn ON cn.MaCN = kd.MaCN
JOIN dbo.SAN_PHAM sp ON sp.MaSP = kd.MaSP
LEFT JOIN dbo.TON_KHO tk ON tk.MaCN = kd.MaCN AND tk.MaSP = kd.MaSP;
GO

-- V08: Danh sach hoa don phuc vu lap va xac nhan thanh toan tai quay
CREATE OR ALTER VIEW dbo.v_UV_LeTan_HoaDon AS
SELECT
    h.MaHD,
    h.MaHV,
    hv.HoTen AS TenHoiVien,
    h.MaCN,
    cn.TenCN,
    h.MaNVLap,
    nv.HoTen AS TenNVLap,
    h.NgayLap,
    h.TrangThaiHD,
    t.TongTruocGiam,
    h.GiamGia,
    t.ThucTra,
    h.ThanhToanLuc
FROM dbo.HOA_DON h
JOIN dbo.v_RB_TienHoaDon t ON t.MaHD = h.MaHD
JOIN dbo.HOI_VIEN hv ON hv.MaHV = h.MaHV
JOIN dbo.CHI_NHANH cn ON cn.MaCN = h.MaCN
JOIN dbo.NHAN_VIEN nv ON nv.MaNV = h.MaNVLap;
GO

-- ----------------------------------------------------------------------------
-- 1.2. Goc nhin HOI VIEN (QT-03, QT-05, QT-08 - an du lieu noi bo & che CCCD)
-- ----------------------------------------------------------------------------

-- V09: Ho so, hang, diem Loyalty va danh sach goi da mua cua hoi vien
CREATE OR ALTER VIEW dbo.v_UV_HoiVien_HoSoVaGoi AS
SELECT
    hv.MaHV,
    hv.HoTen,
    N'********' + RIGHT(hv.CCCD, 4) AS CCCD_Che,
    hv.SoDT,
    hv.Email,
    hv.GioiTinh,
    hv.NgayDangKy,
    COALESCE(ht.TenHang, N'SILVER') AS HangHienTai,
    diem.TongDiemLoyalty,
    g.MaGoiMua,
    gdv.TenGoi,
    dv.TenDV,
    g.NhomSuDung,
    g.BatDauHL,
    g.HetHL,
    g.SoLuotMua,
    CASE
        WHEN g.MaGoiMua IS NULL OR g.SoLuotMua IS NULL THEN NULL
        ELSE g.SoLuotMua - l.SoBuoiPT - l.SoLuotDaTru
    END AS SoLuotCon
FROM dbo.HOI_VIEN hv
LEFT JOIN dbo.v_RB_HangHienTai ht ON ht.MaHV = hv.MaHV
OUTER APPLY (
    SELECT COALESCE(SUM(CONVERT(bigint, d.SoDiemCong)), 0) AS TongDiemLoyalty
    FROM dbo.HOA_DON h
    JOIN dbo.GIAO_DICH_DIEM d ON d.MaHD = h.MaHD
    WHERE h.MaHV = hv.MaHV
      AND h.TrangThaiHD = N'DA_THANH_TOAN'
) diem
LEFT JOIN dbo.v_RB_Goi g ON g.MaHV = hv.MaHV AND g.TrangThaiHD = N'DA_THANH_TOAN'
LEFT JOIN dbo.v_RB_LuotGoi l ON l.MaGoiMua = g.MaGoiMua
LEFT JOIN dbo.GOI_DICH_VU gdv ON gdv.MaGoi = g.MaGoi
LEFT JOIN dbo.DICH_VU dv ON dv.MaDV = g.MaDV;
GO

-- V10: Lich tap PT va trang thai danh gia cua hoi vien
CREATE OR ALTER VIEW dbo.v_UV_HoiVien_LichPT AS
SELECT
    p.MaLichPT,
    g.MaHV,
    p.MaGoiMua,
    gdv.TenGoi,
    p.MaNVHLV,
    hlv.HoTen AS TenHLV,
    p.MaCNDienRa,
    cn.TenCN,
    p.BatDau,
    p.KetThuc,
    p.TrangThaiPT,
    CASE WHEN cpt.MaCheckIn IS NOT NULL THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END AS DaCheckIn,
    dg.SoSao,
    dg.NhanXet,
    dg.ThoiDiemDG
FROM dbo.LICH_PT p
JOIN dbo.v_RB_Goi g ON g.MaGoiMua = p.MaGoiMua
JOIN dbo.GOI_DICH_VU gdv ON gdv.MaGoi = g.MaGoi
JOIN dbo.NHAN_VIEN hlv ON hlv.MaNV = p.MaNVHLV
JOIN dbo.CHI_NHANH cn ON cn.MaCN = p.MaCNDienRa
LEFT JOIN dbo.CHECK_IN_PT cpt ON cpt.MaLichPT = p.MaLichPT
LEFT JOIN dbo.DANH_GIA_PT dg ON dg.MaLichPT = p.MaLichPT;
GO

-- V11: Lich su check-in / check-out cua hoi vien
CREATE OR ALTER VIEW dbo.v_UV_HoiVien_LichSuCheckIn AS
SELECT
    ci.MaCheckIn,
    ci.MaHV,
    ci.MaCN,
    cn.TenCN,
    ci.GioVao,
    ci.GioRa,
    CASE
        WHEN ci.GioRa IS NOT NULL THEN DATEDIFF(minute, ci.GioVao, ci.GioRa)
        ELSE NULL
    END AS ThoiLuongPhut,
    CASE
        WHEN ctd.MaCheckIn IS NOT NULL THEN N'TU_DO'
        WHEN cpt.MaCheckIn IS NOT NULL THEN N'PT'
        ELSE N'KHAC'
    END AS LoaiCheckIn
FROM dbo.LUOT_CHECK_IN ci
JOIN dbo.CHI_NHANH cn ON cn.MaCN = ci.MaCN
LEFT JOIN dbo.CHECK_IN_TU_DO ctd ON ctd.MaCheckIn = ci.MaCheckIn
LEFT JOIN dbo.CHECK_IN_PT cpt ON cpt.MaCheckIn = ci.MaCheckIn;
GO

-- ----------------------------------------------------------------------------
-- 1.3. Goc nhin HUAN LUYEN VIEN - HLV (QT-05 - an CCCD, SDT, Email, Hoa don)
-- ----------------------------------------------------------------------------

-- V12: Lich day PT cua HLV (chi hien ten va gioi tinh hoi vien, an thong tin dinh danh & doanh thu)
CREATE OR ALTER VIEW dbo.v_UV_HLV_LichDay AS
SELECT
    p.MaLichPT,
    p.MaNVHLV,
    hlv.HoTen AS TenHLV,
    p.MaCNDienRa,
    cn.TenCN,
    p.BatDau,
    p.KetThuc,
    p.TrangThaiPT,
    g.MaHV,
    hv.HoTen AS TenHoiVien,
    hv.GioiTinh AS GioiTinhHV,
    gdv.TenGoi,
    CASE WHEN cpt.MaCheckIn IS NOT NULL THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END AS DaCheckInPT
FROM dbo.LICH_PT p
JOIN dbo.NHAN_VIEN hlv ON hlv.MaNV = p.MaNVHLV
JOIN dbo.CHI_NHANH cn ON cn.MaCN = p.MaCNDienRa
JOIN dbo.v_RB_Goi g ON g.MaGoiMua = p.MaGoiMua
JOIN dbo.HOI_VIEN hv ON hv.MaHV = g.MaHV
JOIN dbo.GOI_DICH_VU gdv ON gdv.MaGoi = g.MaGoi
LEFT JOIN dbo.CHECK_IN_PT cpt ON cpt.MaLichPT = p.MaLichPT
WHERE hlv.CoChucNangHLV = 1;
GO

-- V13: Danh gia cua hoi vien danh cho tung HLV (ket hop tong hop RB-81)
CREATE OR ALTER VIEW dbo.v_UV_HLV_DanhGiaCuaToi AS
SELECT
    dg_tong.MaNV AS MaNVHLV,
    dg_tong.HoTen AS TenHLV,
    dg_tong.SoDanhGia AS TongSoDanhGia,
    dg_tong.DiemTrungBinh AS DiemTrungBinhHLV,
    dg_tong.TrangThaiDanhGia,
    p.MaLichPT,
    p.BatDau,
    p.MaCNDienRa,
    cn.TenCN,
    hv.HoTen AS TenHoiVien,
    dg.SoSao,
    dg.NhanXet,
    dg.ThoiDiemDG
FROM dbo.v_RB_DanhGiaHLV dg_tong
LEFT JOIN dbo.LICH_PT p ON p.MaNVHLV = dg_tong.MaNV AND p.TrangThaiPT = N'HOAN_THANH'
LEFT JOIN dbo.DANH_GIA_PT dg ON dg.MaLichPT = p.MaLichPT
LEFT JOIN dbo.CHI_NHANH cn ON cn.MaCN = p.MaCNDienRa
LEFT JOIN dbo.v_RB_Goi g ON g.MaGoiMua = p.MaGoiMua
LEFT JOIN dbo.HOI_VIEN hv ON hv.MaHV = g.MaHV;
GO

-- ----------------------------------------------------------------------------
-- 1.4. Goc nhin QUAN LY (QT-09, QT-10 - bao cao doanh thu, lap day, HLV, cham soc)
-- ----------------------------------------------------------------------------

-- V14: Bao cao doanh thu thang theo chi nhanh (doc truc tiep Extract Table tu 06_optimization.sql)
CREATE OR ALTER VIEW dbo.v_UV_QuanLy_DoanhThuThang AS
SELECT
    tk.Nam,
    tk.Thang,
    tk.MaCN,
    cn.TenCN,
    tk.SoHoaDon,
    tk.TongTruocGiam,
    tk.TongGiamGia,
    tk.DoanhThuThuc,
    tk.CapNhatLuc
FROM dbo.TK_DOANH_THU_THANG tk
JOIN dbo.CHI_NHANH cn ON cn.MaCN = tk.MaCN;
GO

-- V15: Bao cao doanh thu va san luong ban theo goi dich vu / san pham (RB-76, RB-80)
CREATE OR ALTER VIEW dbo.v_UV_QuanLy_DoanhThuMatHang AS
SELECT
    h.MaCN,
    cn.TenCN,
    YEAR(SWITCHOFFSET(h.ThanhToanLuc, '+07:00')) AS Nam,
    MONTH(SWITCHOFFSET(h.ThanhToanLuc, '+07:00')) AS Thang,
    CASE WHEN c.MaGoi IS NOT NULL THEN N'GOI_DICH_VU' ELSE N'SAN_PHAM' END AS LoaiMatHang,
    COALESCE(c.MaGoi, c.MaSP) AS MaMatHang,
    COALESCE(g.TenGoi, sp.TenSP) AS TenMatHang,
    SUM(CONVERT(bigint, c.SoLuong)) AS TongSoLuongBan,
    SUM(CONVERT(decimal(18,2), c.SoLuong) * c.DonGia) AS DoanhThuTruocGiam,
    SUM(CONVERT(decimal(18,2), c.GiamGiaPB)) AS TongGiamGiaPB,
    SUM(CONVERT(decimal(18,2), c.SoLuong) * c.DonGia - c.GiamGiaPB) AS DoanhThuSauGiam
FROM dbo.HOA_DON h
JOIN dbo.CHI_NHANH cn ON cn.MaCN = h.MaCN
JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD = h.MaHD
LEFT JOIN dbo.GOI_DICH_VU g ON g.MaGoi = c.MaGoi
LEFT JOIN dbo.SAN_PHAM sp ON sp.MaSP = c.MaSP
WHERE h.TrangThaiHD = N'DA_THANH_TOAN'
GROUP BY
    h.MaCN,
    cn.TenCN,
    YEAR(SWITCHOFFSET(h.ThanhToanLuc, '+07:00')),
    MONTH(SWITCHOFFSET(h.ThanhToanLuc, '+07:00')),
    CASE WHEN c.MaGoi IS NOT NULL THEN N'GOI_DICH_VU' ELSE N'SAN_PHAM' END,
    COALESCE(c.MaGoi, c.MaSP),
    COALESCE(g.TenGoi, sp.TenSP);
GO

-- V16: Bao cao hieu suat HLV (so buoi hoan thanh, da dat, huy va danh gia RB-81)
CREATE OR ALTER VIEW dbo.v_UV_QuanLy_HieuSuatHLV AS
SELECT
    dg.MaNV AS MaNVHLV,
    dg.HoTen AS TenHLV,
    ct.MaCN AS MaCNHienTai,
    cn.TenCN AS TenCNHienTai,
    COALESCE(pt.SoBuoiHoanThanh, 0) AS SoBuoiHoanThanh,
    COALESCE(pt.SoBuoiDaDat, 0) AS SoBuoiDaDat,
    COALESCE(pt.SoBuoiDaHuy, 0) AS SoBuoiDaHuy,
    dg.SoDanhGia,
    dg.DiemTrungBinh,
    dg.TrangThaiDanhGia
FROM dbo.v_RB_DanhGiaHLV dg
LEFT JOIN dbo.v_RB_CongTacHienTai ct ON ct.MaNV = dg.MaNV
LEFT JOIN dbo.CHI_NHANH cn ON cn.MaCN = ct.MaCN
OUTER APPLY (
    SELECT
        SUM(CASE WHEN p.TrangThaiPT = N'HOAN_THANH' THEN 1 ELSE 0 END) AS SoBuoiHoanThanh,
        SUM(CASE WHEN p.TrangThaiPT = N'DA_DAT' THEN 1 ELSE 0 END) AS SoBuoiDaDat,
        SUM(CASE WHEN p.TrangThaiPT = N'DA_HUY' THEN 1 ELSE 0 END) AS SoBuoiDaHuy
    FROM dbo.LICH_PT p
    WHERE p.MaNVHLV = dg.MaNV
) pt;
GO

-- V17: Tra cuu hoi vien can cham soc (goi sap het han / lau chua quay lai tap - QT-10)
CREATE OR ALTER VIEW dbo.v_UV_QuanLy_HoiVienCanChamSoc AS
SELECT
    hv.MaHV,
    hv.HoTen,
    hv.SoDT,
    hv.Email,
    COALESCE(ht.TenHang, N'SILVER') AS HangHienTai,
    ci.LanCheckInCuoi,
    ci.TongLuotCheckIn,
    goi.HanGoiXaNhat,
    goi.SoGoiDaMua
FROM dbo.HOI_VIEN hv
LEFT JOIN dbo.v_RB_HangHienTai ht ON ht.MaHV = hv.MaHV
OUTER APPLY (
    SELECT
        MAX(i.GioVao) AS LanCheckInCuoi,
        COUNT_BIG(*) AS TongLuotCheckIn
    FROM dbo.LUOT_CHECK_IN i
    WHERE i.MaHV = hv.MaHV
) ci
OUTER APPLY (
    SELECT
        MAX(g.HetHL) AS HanGoiXaNhat,
        COUNT_BIG(*) AS SoGoiDaMua
    FROM dbo.v_RB_Goi g
    WHERE g.MaHV = hv.MaHV
      AND g.TrangThaiHD = N'DA_THANH_TOAN'
) goi;
GO

-- V18: Thong ke phan bo hang hoi vien (so luong va ty le % - QT-10)
CREATE OR ALTER VIEW dbo.v_UV_QuanLy_PhanBoHang AS
SELECT
    hh.MaHang,
    hh.TenHang,
    hh.NguongChiTieu12Th,
    COUNT_BIG(ht.MaHV) AS SoHoiVien,
    CAST(
        COUNT_BIG(ht.MaHV) * 100.0 / NULLIF(SUM(COUNT_BIG(ht.MaHV)) OVER (), 0)
        AS decimal(5,2)
    ) AS TyLePhanTram
FROM dbo.HANG_HOI_VIEN hh
LEFT JOIN dbo.v_RB_HangHienTai ht ON ht.MaHang = hh.MaHang
GROUP BY hh.MaHang, hh.TenHang, hh.NguongChiTieu12Th;
GO

-- V19: Bao cao luot check-in theo chi nhanh va khung gio (bo tro cung fn_RB_LapDay - QT-10)
CREATE OR ALTER VIEW dbo.v_UV_QuanLy_CheckInKhungGio AS
SELECT
    ci.MaCN,
    cn.TenCN,
    cn.SucChua,
    CONVERT(date, SWITCHOFFSET(ci.GioVao, '+07:00')) AS NgayTap,
    DATEPART(hour, SWITCHOFFSET(ci.GioVao, '+07:00')) AS KhungGio,
    COUNT_BIG(*) AS SoLuotCheckIn,
    COUNT_BIG(DISTINCT ci.MaHV) AS SoHoiVienKhacNhau,
    SUM(CASE WHEN ci.GioRa IS NULL THEN 1 ELSE 0 END) AS SoLuotChuaCheckOut
FROM dbo.LUOT_CHECK_IN ci
JOIN dbo.CHI_NHANH cn ON cn.MaCN = ci.MaCN
GROUP BY
    ci.MaCN,
    cn.TenCN,
    cn.SucChua,
    CONVERT(date, SWITCHOFFSET(ci.GioVao, '+07:00')),
    DATEPART(hour, SWITCHOFFSET(ci.GioVao, '+07:00'));
GO

-- V20: Doi soat can cu hoa hong ban hang theo nhan vien va chi nhanh (QT-06, QT-09)
CREATE OR ALTER VIEW dbo.v_UV_QuanLy_HoaHongBanHang AS
SELECT
    hh.MaCN,
    cn.TenCN,
    hh.MaNVLap,
    nv.HoTen AS TenNVLap,
    hh.ThanhToanLuc,
    hh.MaHD,
    hh.SoDong,
    hh.MaSP,
    sp.TenSP,
    hh.TienSauGiam,
    hh.MucHoaHong,
    CAST(
        CASE
            WHEN hh.MucHoaHong IS NOT NULL THEN ROUND(hh.TienSauGiam * hh.MucHoaHong / 100.0, 2)
            ELSE NULL
        END AS decimal(18,2)
    ) AS TienHoaHongDuKien,
    hh.DoiSoat
FROM dbo.v_RB_CanCuHoaHongBanHang hh
JOIN dbo.CHI_NHANH cn ON cn.MaCN = hh.MaCN
JOIN dbo.NHAN_VIEN nv ON nv.MaNV = hh.MaNVLap
JOIN dbo.SAN_PHAM sp ON sp.MaSP = hh.MaSP;
GO


-- ============================================================================
-- PHAN 2: STEP 4 - THIET KE ROLES & TEST USERS (WITHOUT LOGIN)
-- ============================================================================

IF DATABASE_PRINCIPAL_ID(N'rl_LeTan')   IS NULL CREATE ROLE rl_LeTan;
IF DATABASE_PRINCIPAL_ID(N'rl_HoiVien') IS NULL CREATE ROLE rl_HoiVien;
IF DATABASE_PRINCIPAL_ID(N'rl_HLV')     IS NULL CREATE ROLE rl_HLV;
IF DATABASE_PRINCIPAL_ID(N'rl_QuanLy')  IS NULL CREATE ROLE rl_QuanLy;
GO

IF DATABASE_PRINCIPAL_ID(N'u_test_letan')   IS NULL CREATE USER u_test_letan   WITHOUT LOGIN;
IF DATABASE_PRINCIPAL_ID(N'u_test_hoivien') IS NULL CREATE USER u_test_hoivien WITHOUT LOGIN;
IF DATABASE_PRINCIPAL_ID(N'u_test_hlv')     IS NULL CREATE USER u_test_hlv     WITHOUT LOGIN;
IF DATABASE_PRINCIPAL_ID(N'u_test_quanly')  IS NULL CREATE USER u_test_quanly  WITHOUT LOGIN;
GO

ALTER ROLE rl_LeTan   ADD MEMBER u_test_letan;
ALTER ROLE rl_HoiVien ADD MEMBER u_test_hoivien;
ALTER ROLE rl_HLV     ADD MEMBER u_test_hlv;
ALTER ROLE rl_QuanLy  ADD MEMBER u_test_quanly;
GO


-- ============================================================================
-- PHAN 3: THIET LAP PHAN QUYEN (GRANT / DENY) - LEAST PRIVILEGE
-- ============================================================================
-- Nguyen tac:
--   1. Chan truy cap truc tiep (DENY SELECT/INSERT/UPDATE/DELETE) tren 27 bang goc
--      va bang extract TK_DOANH_THU_THANG cho ca 4 Role nghiep vu.
--   2. Nho Ownership Chaining (tat ca bang, view, thu tuc cung chu so huu dbo),
--      user van doc du lieu hop le qua View va ghi du lieu hop le qua Stored Procedure,
--      nhung bi tu choi (Msg 229) neu co tinh truy van/sua/xoa truc tiep bang goc.

DECLARE @BangGoc TABLE (TenBang sysname PRIMARY KEY);
INSERT INTO @BangGoc (TenBang) VALUES
    (N'CHI_NHANH'), (N'SAN_PHAM'), (N'KINH_DOANH_SAN_PHAM'), (N'SP_CHINH_SACH_HOA_HONG'),
    (N'TON_KHO'), (N'DICH_VU'), (N'CHI_NHANH_DICH_VU'), (N'GOI_DICH_VU'),
    (N'HANG_HOI_VIEN'), (N'HOI_VIEN'), (N'LICH_SU_HANG'), (N'NHAN_VIEN'),
    (N'HOA_DON'), (N'GIAO_DICH_THANH_TOAN'), (N'CHI_TIET_HOA_DON'), (N'GOI_DA_MUA'),
    (N'SU_DUNG_DICH_VU'), (N'LICH_PT'), (N'LUOT_CHECK_IN'), (N'CHECK_IN_TU_DO'),
    (N'CHECK_IN_PT'), (N'NHAT_KY_SUA_CHECK_IN'), (N'DANH_GIA_PT'), (N'GIAO_DICH_DIEM'),
    (N'NV_CHINH_SACH_HOA_HONG'), (N'LICH_SU_LUONG'), (N'LICH_SU_CONG_TAC'),
    (N'TK_DOANH_THU_THANG');

DECLARE @tbl sysname, @sql nvarchar(max);
DECLARE cur_deny CURSOR LOCAL FAST_FORWARD FOR SELECT TenBang FROM @BangGoc;
OPEN cur_deny;
FETCH NEXT FROM cur_deny INTO @tbl;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @sql = N'DENY SELECT, INSERT, UPDATE, DELETE ON dbo.' + QUOTENAME(@tbl)
             + N' TO rl_LeTan, rl_HoiVien, rl_HLV, rl_QuanLy;';
    EXEC sys.sp_executesql @sql;
    FETCH NEXT FROM cur_deny INTO @tbl;
END;
CLOSE cur_deny;
DEALLOCATE cur_deny;
GO

-- 3.2. Cap quyen SELECT tren cac User Views cho tung Role

-- Role: rl_LeTan
GRANT SELECT ON dbo.v_UV_DanhMuc_DichVuGoi    TO rl_LeTan;
GRANT SELECT ON dbo.v_UV_DanhMuc_HLV          TO rl_LeTan;
GRANT SELECT ON dbo.v_UV_LeTan_HoiVien        TO rl_LeTan;
GRANT SELECT ON dbo.v_UV_LeTan_GoiHieuLuc     TO rl_LeTan;
GRANT SELECT ON dbo.v_UV_LeTan_CheckInDangMo  TO rl_LeTan;
GRANT SELECT ON dbo.v_UV_LeTan_LichPT         TO rl_LeTan;
GRANT SELECT ON dbo.v_UV_LeTan_TonKhoGiaBan   TO rl_LeTan;
GRANT SELECT ON dbo.v_UV_LeTan_HoaDon         TO rl_LeTan;

DENY SELECT ON dbo.v_UV_QuanLy_DoanhThuThang   TO rl_LeTan;
DENY SELECT ON dbo.v_UV_QuanLy_DoanhThuMatHang TO rl_LeTan;
DENY SELECT ON dbo.v_UV_QuanLy_HieuSuatHLV     TO rl_LeTan;
DENY SELECT ON dbo.v_UV_QuanLy_HoaHongBanHang  TO rl_LeTan;
GO

-- Role: rl_HoiVien
GRANT SELECT ON dbo.v_UV_DanhMuc_DichVuGoi     TO rl_HoiVien;
GRANT SELECT ON dbo.v_UV_DanhMuc_HLV           TO rl_HoiVien;
GRANT SELECT ON dbo.v_UV_HoiVien_HoSoVaGoi     TO rl_HoiVien;
GRANT SELECT ON dbo.v_UV_HoiVien_LichPT        TO rl_HoiVien;
GRANT SELECT ON dbo.v_UV_HoiVien_LichSuCheckIn TO rl_HoiVien;

DENY SELECT ON dbo.v_UV_LeTan_HoiVien          TO rl_HoiVien;
DENY SELECT ON dbo.v_UV_LeTan_HoaDon           TO rl_HoiVien;
DENY SELECT ON dbo.v_UV_HLV_LichDay            TO rl_HoiVien;
DENY SELECT ON dbo.v_UV_QuanLy_DoanhThuThang   TO rl_HoiVien;
GO

-- Role: rl_HLV
GRANT SELECT ON dbo.v_UV_DanhMuc_DichVuGoi TO rl_HLV;
GRANT SELECT ON dbo.v_UV_DanhMuc_HLV       TO rl_HLV;
GRANT SELECT ON dbo.v_UV_HLV_LichDay       TO rl_HLV;
GRANT SELECT ON dbo.v_UV_HLV_DanhGiaCuaToi TO rl_HLV;

DENY SELECT ON dbo.v_UV_LeTan_HoiVien         TO rl_HLV;
DENY SELECT ON dbo.v_UV_LeTan_HoaDon          TO rl_HLV;
DENY SELECT ON dbo.v_UV_QuanLy_DoanhThuThang  TO rl_HLV;
DENY SELECT ON dbo.v_UV_QuanLy_HoaHongBanHang TO rl_HLV;
GO

-- Role: rl_QuanLy
GRANT SELECT ON dbo.v_UV_DanhMuc_DichVuGoi        TO rl_QuanLy;
GRANT SELECT ON dbo.v_UV_DanhMuc_HLV              TO rl_QuanLy;
GRANT SELECT ON dbo.v_UV_LeTan_HoiVien            TO rl_QuanLy;
GRANT SELECT ON dbo.v_UV_LeTan_CheckInDangMo      TO rl_QuanLy;
GRANT SELECT ON dbo.v_UV_LeTan_TonKhoGiaBan       TO rl_QuanLy;
GRANT SELECT ON dbo.v_UV_LeTan_HoaDon             TO rl_QuanLy;
GRANT SELECT ON dbo.v_UV_QuanLy_DoanhThuThang     TO rl_QuanLy;
GRANT SELECT ON dbo.v_UV_QuanLy_DoanhThuMatHang   TO rl_QuanLy;
GRANT SELECT ON dbo.v_UV_QuanLy_HieuSuatHLV       TO rl_QuanLy;
GRANT SELECT ON dbo.v_UV_QuanLy_HoiVienCanChamSoc TO rl_QuanLy;
GRANT SELECT ON dbo.v_UV_QuanLy_PhanBoHang        TO rl_QuanLy;
GRANT SELECT ON dbo.v_UV_QuanLy_CheckInKhungGio   TO rl_QuanLy;
GRANT SELECT ON dbo.v_UV_QuanLy_HoaHongBanHang    TO rl_QuanLy;
GRANT SELECT ON dbo.fn_RB_LapDay                  TO rl_QuanLy;
GO

-- 3.3. Cap quyen EXECUTE tren Stored Procedures (usp_TV2_* va usp_* cua TV1)

-- Role: rl_LeTan
GRANT EXECUTE ON dbo.usp_TV2_TraCuuHoiVien     TO rl_LeTan;
GRANT EXECUTE ON dbo.usp_TV2_DangKyHoiVien     TO rl_LeTan;
GRANT EXECUTE ON dbo.usp_TV2_LapHoaDon         TO rl_LeTan;
GRANT EXECUTE ON dbo.usp_TV2_XacNhanThanhToan  TO rl_LeTan;
GRANT EXECUTE ON dbo.usp_TV2_DatLichPT         TO rl_LeTan;
GRANT EXECUTE ON dbo.usp_TV2_ChuyenTrangThaiPT TO rl_LeTan;
GRANT EXECUTE ON dbo.usp_TV2_CheckIn           TO rl_LeTan;
GRANT EXECUTE ON dbo.usp_TV2_CheckOut          TO rl_LeTan;
GRANT EXECUTE ON dbo.usp_HieuChinhCheckIn      TO rl_LeTan;

DENY EXECUTE ON dbo.usp_TV2_DoanhThu              TO rl_LeTan;
DENY EXECUTE ON dbo.usp_TV2_CapNhatDoanhThuThang  TO rl_LeTan;
DENY EXECUTE ON dbo.usp_HoaHongPTThang            TO rl_LeTan;
DENY EXECUTE ON dbo.usp_LuongApDung               TO rl_LeTan;
DENY EXECUTE ON dbo.usp_DieuChuyenLienTuc         TO rl_LeTan;
DENY EXECUTE ON dbo.usp_ThemChiNhanh              TO rl_LeTan;
DENY EXECUTE ON dbo.usp_KiemKeTon                 TO rl_LeTan;
GO

-- Role: rl_HoiVien
GRANT EXECUTE ON dbo.usp_TV2_DatLichPT         TO rl_HoiVien;
GRANT EXECUTE ON dbo.usp_TV2_ChuyenTrangThaiPT TO rl_HoiVien;
GRANT EXECUTE ON dbo.usp_DanhGiaPT             TO rl_HoiVien;

DENY EXECUTE ON dbo.usp_TV2_DangKyHoiVien         TO rl_HoiVien;
DENY EXECUTE ON dbo.usp_TV2_LapHoaDon             TO rl_HoiVien;
DENY EXECUTE ON dbo.usp_TV2_XacNhanThanhToan      TO rl_HoiVien;
DENY EXECUTE ON dbo.usp_TV2_CheckIn               TO rl_HoiVien;
DENY EXECUTE ON dbo.usp_TV2_CheckOut              TO rl_HoiVien;
DENY EXECUTE ON dbo.usp_TV2_DoanhThu              TO rl_HoiVien;
DENY EXECUTE ON dbo.usp_KiemKeTon                 TO rl_HoiVien;
DENY EXECUTE ON dbo.usp_HoaHongPTThang            TO rl_HoiVien;
GO

-- Role: rl_HLV
GRANT EXECUTE ON dbo.usp_TV2_ChuyenTrangThaiPT TO rl_HLV;

DENY EXECUTE ON dbo.usp_TV2_DangKyHoiVien         TO rl_HLV;
DENY EXECUTE ON dbo.usp_TV2_LapHoaDon             TO rl_HLV;
DENY EXECUTE ON dbo.usp_TV2_XacNhanThanhToan      TO rl_HLV;
DENY EXECUTE ON dbo.usp_TV2_DoanhThu              TO rl_HLV;
DENY EXECUTE ON dbo.usp_KiemKeTon                 TO rl_HLV;
DENY EXECUTE ON dbo.usp_LuongApDung               TO rl_HLV;
GO

-- Role: rl_QuanLy
GRANT EXECUTE ON dbo.usp_TV2_TraCuuHoiVien        TO rl_QuanLy;
GRANT EXECUTE ON dbo.usp_TV2_DoanhThu             TO rl_QuanLy;
GRANT EXECUTE ON dbo.usp_TV2_CapNhatDoanhThuThang TO rl_QuanLy;
GRANT EXECUTE ON dbo.usp_HoaHongPTThang           TO rl_QuanLy;
GRANT EXECUTE ON dbo.usp_LuongApDung              TO rl_QuanLy;
GRANT EXECUTE ON dbo.usp_DieuChuyenLienTuc        TO rl_QuanLy;
GRANT EXECUTE ON dbo.usp_ThemChiNhanh             TO rl_QuanLy;
GRANT EXECUTE ON dbo.usp_KiemKeTon                TO rl_QuanLy;
GRANT EXECUTE ON dbo.usp_HieuChinhCheckIn         TO rl_QuanLy;
GRANT EXECUTE ON dbo.usp_RaSoatHang               TO rl_QuanLy;

DENY EXECUTE ON dbo.usp_DanhGiaPT                 TO rl_QuanLy;
GO


-- ============================================================================
-- PHAN 4: KIEM THU PHAN QUYEN TU DONG (14 CA TEST: 6 ALLOW + 8 DENY)
-- ============================================================================
-- Boc lenh kiem thu trong sp_executesql (child scope) de TRY...CATCH bat chac
-- chan loi Msg 229 (permission denied) ma khong bi ngat batch.
-- Bang bien @KetQua giu nguyen du lieu sau ROLLBACK; DB baseline khong bi thay doi.

SET XACT_ABORT OFF;
DECLARE @Caller sysname = USER_NAME();
DECLARE @KetQua TABLE (
    MaCaTest   varchar(10)   PRIMARY KEY,
    UserTest   sysname       NOT NULL,
    MoTa       nvarchar(200) NOT NULL,
    KyVong     varchar(10)   NOT NULL,
    ThucTe     varchar(10)   NOT NULL,
    TrangThai  varchar(10)   NOT NULL,
    ChiTietLoi nvarchar(400) NULL
);

DECLARE @cnt bigint, @err int, @msg nvarchar(400);

-- ---------------- NHOM A: QUYEN HOP LE (KY VONG: ALLOW) ----------------

-- SEC-01: Le tan doc View v_UV_LeTan_HoiVien (Ownership Chaining qua HOI_VIEN bi DENY)
BEGIN TRY
    EXECUTE AS USER = N'u_test_letan';
    EXEC sys.sp_executesql N'SELECT @c = COUNT_BIG(*) FROM dbo.v_UV_LeTan_HoiVien;', N'@c bigint OUTPUT', @c = @cnt OUTPUT;
    REVERT;
    INSERT INTO @KetQua VALUES ('SEC-01', 'u_test_letan', N'SELECT dbo.v_UV_LeTan_HoiVien', 'ALLOW', 'ALLOW', 'PASS', CONCAT(N'Doc thanh cong ', @cnt, N' dong'));
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    INSERT INTO @KetQua VALUES ('SEC-01', 'u_test_letan', N'SELECT dbo.v_UV_LeTan_HoiVien', 'ALLOW', 'DENY', 'FAIL', CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- SEC-02: Le tan ghi du lieu qua SP usp_TV2_DangKyHoiVien (ROLLBACK de giu sach baseline)
BEGIN TRY
    BEGIN TRAN;
    EXECUTE AS USER = N'u_test_letan';
    EXEC sys.sp_executesql N'
        EXEC dbo.usp_TV2_DangKyHoiVien
            @MaHV = 999000001, @CCCD = ''999988887777'', @HoTen = N''Test Security TV3'',
            @SoDT = ''0909999888'', @NgaySinh = ''1998-05-10'', @NgayDangKy = ''2025-12-16'';';
    REVERT;
    ROLLBACK;
    INSERT INTO @KetQua VALUES ('SEC-02', 'u_test_letan', N'EXEC dbo.usp_TV2_DangKyHoiVien (ROLLBACK)', 'ALLOW', 'ALLOW', 'PASS', N'Ghi qua SP thanh cong va da ROLLBACK');
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    IF XACT_STATE() <> 0 ROLLBACK;
    INSERT INTO @KetQua VALUES ('SEC-02', 'u_test_letan', N'EXEC dbo.usp_TV2_DangKyHoiVien (ROLLBACK)', 'ALLOW', 'DENY', 'FAIL', CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- SEC-03: Hoi vien xem ho so, hang, diem va goi qua View cua minh
BEGIN TRY
    EXECUTE AS USER = N'u_test_hoivien';
    EXEC sys.sp_executesql N'SELECT @c = COUNT_BIG(*) FROM dbo.v_UV_HoiVien_HoSoVaGoi WHERE MaHV = 1;', N'@c bigint OUTPUT', @c = @cnt OUTPUT;
    REVERT;
    INSERT INTO @KetQua VALUES ('SEC-03', 'u_test_hoivien', N'SELECT dbo.v_UV_HoiVien_HoSoVaGoi', 'ALLOW', 'ALLOW', 'PASS', CONCAT(N'Doc thanh cong ', @cnt, N' dong (CCCD da che)'));
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    INSERT INTO @KetQua VALUES ('SEC-03', 'u_test_hoivien', N'SELECT dbo.v_UV_HoiVien_HoSoVaGoi', 'ALLOW', 'DENY', 'FAIL', CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- SEC-04: HLV xem lich day PT cua minh (an CCCD va hoa don hoi vien)
BEGIN TRY
    EXECUTE AS USER = N'u_test_hlv';
    EXEC sys.sp_executesql N'SELECT @c = COUNT_BIG(*) FROM dbo.v_UV_HLV_LichDay WHERE MaNVHLV = 101;', N'@c bigint OUTPUT', @c = @cnt OUTPUT;
    REVERT;
    INSERT INTO @KetQua VALUES ('SEC-04', 'u_test_hlv', N'SELECT dbo.v_UV_HLV_LichDay', 'ALLOW', 'ALLOW', 'PASS', CONCAT(N'Doc thanh cong ', @cnt, N' buoi day'));
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    INSERT INTO @KetQua VALUES ('SEC-04', 'u_test_hlv', N'SELECT dbo.v_UV_HLV_LichDay', 'ALLOW', 'DENY', 'FAIL', CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- SEC-05: Quan ly doc bao cao doanh thu thang (qua Extract Table TK_DOANH_THU_THANG)
BEGIN TRY
    EXECUTE AS USER = N'u_test_quanly';
    EXEC sys.sp_executesql N'SELECT @c = COUNT_BIG(*) FROM dbo.v_UV_QuanLy_DoanhThuThang;', N'@c bigint OUTPUT', @c = @cnt OUTPUT;
    REVERT;
    INSERT INTO @KetQua VALUES ('SEC-05', 'u_test_quanly', N'SELECT dbo.v_UV_QuanLy_DoanhThuThang', 'ALLOW', 'ALLOW', 'PASS', CONCAT(N'Doc thanh cong ', @cnt, N' dong doanh thu thang'));
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    INSERT INTO @KetQua VALUES ('SEC-05', 'u_test_quanly', N'SELECT dbo.v_UV_QuanLy_DoanhThuThang', 'ALLOW', 'DENY', 'FAIL', CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- SEC-06: Quan ly goi ham tinh ty le lap day fn_RB_LapDay (RB-77/79)
BEGIN TRY
    EXECUTE AS USER = N'u_test_quanly';
    EXEC sys.sp_executesql
        N'SELECT @c = COUNT_BIG(*) FROM dbo.fn_RB_LapDay(1, ''2025-12-15T06:00:00+07:00'', ''2025-12-15T20:00:00+07:00'');',
        N'@c bigint OUTPUT', @c = @cnt OUTPUT;
    REVERT;
    INSERT INTO @KetQua VALUES ('SEC-06', 'u_test_quanly', N'SELECT dbo.fn_RB_LapDay (ty le lap day)', 'ALLOW', 'ALLOW', 'PASS', CONCAT(N'Doc thanh cong ', @cnt, N' dong'));
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    INSERT INTO @KetQua VALUES ('SEC-06', 'u_test_quanly', N'SELECT dbo.fn_RB_LapDay (ty le lap day)', 'ALLOW', 'DENY', 'FAIL', CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- ---------------- NHOM B: QUYEN BI TU CHOI (KY VONG: DENY - Msg 229) ----------------

-- SEC-07: Le tan doc truc tiep bang LICH_SU_LUONG
BEGIN TRY
    EXECUTE AS USER = N'u_test_letan';
    EXEC sys.sp_executesql N'SELECT @c = COUNT_BIG(*) FROM dbo.LICH_SU_LUONG;', N'@c bigint OUTPUT', @c = @cnt OUTPUT;
    REVERT;
    INSERT INTO @KetQua VALUES ('SEC-07', 'u_test_letan', N'SELECT truc tiep dbo.LICH_SU_LUONG', 'DENY', 'ALLOW', 'FAIL', N'Khong bi chan!');
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    INSERT INTO @KetQua VALUES ('SEC-07', 'u_test_letan', N'SELECT truc tiep dbo.LICH_SU_LUONG', 'DENY', 'DENY', CASE WHEN @err = 229 THEN 'PASS' ELSE 'FAIL' END, CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- SEC-08: Le tan xem View doanh thu cua Quan ly
BEGIN TRY
    EXECUTE AS USER = N'u_test_letan';
    EXEC sys.sp_executesql N'SELECT @c = COUNT_BIG(*) FROM dbo.v_UV_QuanLy_DoanhThuThang;', N'@c bigint OUTPUT', @c = @cnt OUTPUT;
    REVERT;
    INSERT INTO @KetQua VALUES ('SEC-08', 'u_test_letan', N'SELECT dbo.v_UV_QuanLy_DoanhThuThang', 'DENY', 'ALLOW', 'FAIL', N'Khong bi chan!');
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    INSERT INTO @KetQua VALUES ('SEC-08', 'u_test_letan', N'SELECT dbo.v_UV_QuanLy_DoanhThuThang', 'DENY', 'DENY', CASE WHEN @err = 229 THEN 'PASS' ELSE 'FAIL' END, CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- SEC-09: Le tan DELETE truc tiep bang HOI_VIEN
BEGIN TRY
    BEGIN TRAN;
    EXECUTE AS USER = N'u_test_letan';
    EXEC sys.sp_executesql N'DELETE FROM dbo.HOI_VIEN WHERE MaHV = -1;';
    REVERT;
    ROLLBACK;
    INSERT INTO @KetQua VALUES ('SEC-09', 'u_test_letan', N'DELETE truc tiep dbo.HOI_VIEN', 'DENY', 'ALLOW', 'FAIL', N'Khong bi chan!');
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    IF XACT_STATE() <> 0 ROLLBACK;
    INSERT INTO @KetQua VALUES ('SEC-09', 'u_test_letan', N'DELETE truc tiep dbo.HOI_VIEN', 'DENY', 'DENY', CASE WHEN @err = 229 THEN 'PASS' ELSE 'FAIL' END, CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- SEC-10: Hoi vien doc truc tiep bang HOI_VIEN (chua CCCD hoi vien khac)
BEGIN TRY
    EXECUTE AS USER = N'u_test_hoivien';
    EXEC sys.sp_executesql N'SELECT @c = COUNT_BIG(*) FROM dbo.HOI_VIEN;', N'@c bigint OUTPUT', @c = @cnt OUTPUT;
    REVERT;
    INSERT INTO @KetQua VALUES ('SEC-10', 'u_test_hoivien', N'SELECT truc tiep dbo.HOI_VIEN', 'DENY', 'ALLOW', 'FAIL', N'Khong bi chan!');
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    INSERT INTO @KetQua VALUES ('SEC-10', 'u_test_hoivien', N'SELECT truc tiep dbo.HOI_VIEN', 'DENY', 'DENY', CASE WHEN @err = 229 THEN 'PASS' ELSE 'FAIL' END, CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- SEC-11: Hoi vien goi thu tuc xac nhan thanh toan
BEGIN TRY
    BEGIN TRAN;
    EXECUTE AS USER = N'u_test_hoivien';
    EXEC sys.sp_executesql N'EXEC dbo.usp_TV2_XacNhanThanhToan 1, 999999, N''TIEN_MAT'', 100000, ''2025-12-16T08:00:00+07:00'';';
    REVERT;
    ROLLBACK;
    INSERT INTO @KetQua VALUES ('SEC-11', 'u_test_hoivien', N'EXEC dbo.usp_TV2_XacNhanThanhToan', 'DENY', 'ALLOW', 'FAIL', N'Khong bi chan!');
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    IF XACT_STATE() <> 0 ROLLBACK;
    INSERT INTO @KetQua VALUES ('SEC-11', 'u_test_hoivien', N'EXEC dbo.usp_TV2_XacNhanThanhToan', 'DENY', 'DENY', CASE WHEN @err = 229 THEN 'PASS' ELSE 'FAIL' END, CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- SEC-12: HLV xem View ho so day du (co CCCD) cua Le tan
BEGIN TRY
    EXECUTE AS USER = N'u_test_hlv';
    EXEC sys.sp_executesql N'SELECT @c = COUNT_BIG(*) FROM dbo.v_UV_LeTan_HoiVien;', N'@c bigint OUTPUT', @c = @cnt OUTPUT;
    REVERT;
    INSERT INTO @KetQua VALUES ('SEC-12', 'u_test_hlv', N'SELECT dbo.v_UV_LeTan_HoiVien (co CCCD)', 'DENY', 'ALLOW', 'FAIL', N'Khong bi chan!');
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    INSERT INTO @KetQua VALUES ('SEC-12', 'u_test_hlv', N'SELECT dbo.v_UV_LeTan_HoiVien (co CCCD)', 'DENY', 'DENY', CASE WHEN @err = 229 THEN 'PASS' ELSE 'FAIL' END, CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- SEC-13: HLV goi thu tuc kiem ke ton kho
BEGIN TRY
    BEGIN TRAN;
    EXECUTE AS USER = N'u_test_hlv';
    EXEC sys.sp_executesql N'EXEC dbo.usp_KiemKeTon 1, 1, 100;';
    REVERT;
    ROLLBACK;
    INSERT INTO @KetQua VALUES ('SEC-13', 'u_test_hlv', N'EXEC dbo.usp_KiemKeTon', 'DENY', 'ALLOW', 'FAIL', N'Khong bi chan!');
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    IF XACT_STATE() <> 0 ROLLBACK;
    INSERT INTO @KetQua VALUES ('SEC-13', 'u_test_hlv', N'EXEC dbo.usp_KiemKeTon', 'DENY', 'DENY', CASE WHEN @err = 229 THEN 'PASS' ELSE 'FAIL' END, CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- SEC-14: Quan ly UPDATE truc tiep bang HOA_DON (ep ghi qua Stored Procedure)
BEGIN TRY
    BEGIN TRAN;
    EXECUTE AS USER = N'u_test_quanly';
    EXEC sys.sp_executesql N'UPDATE dbo.HOA_DON SET GiamGia = 0 WHERE MaHD = -1;';
    REVERT;
    ROLLBACK;
    INSERT INTO @KetQua VALUES ('SEC-14', 'u_test_quanly', N'UPDATE truc tiep dbo.HOA_DON', 'DENY', 'ALLOW', 'FAIL', N'Khong bi chan!');
END TRY
BEGIN CATCH
    SELECT @err = ERROR_NUMBER(), @msg = ERROR_MESSAGE();
    IF USER_NAME() <> @Caller REVERT;
    IF XACT_STATE() <> 0 ROLLBACK;
    INSERT INTO @KetQua VALUES ('SEC-14', 'u_test_quanly', N'UPDATE truc tiep dbo.HOA_DON', 'DENY', 'DENY', CASE WHEN @err = 229 THEN 'PASS' ELSE 'FAIL' END, CONCAT(N'Msg ', @err, N': ', @msg));
END CATCH;

-- Xuat bang tong hop ket qua kiem thu bao mat
SELECT MaCaTest, UserTest, MoTa, KyVong, ThucTe, TrangThai, ChiTietLoi
FROM @KetQua
ORDER BY MaCaTest;

IF EXISTS (SELECT 1 FROM @KetQua WHERE TrangThai <> 'PASS')
    THROW 51799, N'Co ca kiem thu phan quyen khong dat (FAIL). Kiem tra bang ket qua o tren.', 1;
GO
