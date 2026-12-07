/*
FitLife Hub – Cài mới trên SQL Server 2016 SP1+ sau 01_schema_da_ra_soat.sql.
Chạy trước khi nạp dữ liệu. Gồm 27 quan hệ theo thiết kế của nhóm.
Mã triển khai cần dùng khi nạp danh mục:
  TrangThaiSP = DANG_KINH_DOANH; TrangThaiCungCap = DANG_CUNG_CAP.
  NhomSuDung = TU_DO (Gym/Yoga/GroupX), PT hoặc THEO_LUOT (Spa/Sauna...).
  LoaiGoi = VE_SPA_LE cho vé lẻ Spa; gói giới hạn có SoLuotQD > 0.
  HinhThuc = TIEN_MAT, VNPAY hoặc THE. Hạng gồm SILVER, GOLD, PLATINUM.
  GioHoatDong dùng HH:mm-HH:mm hoặc 24/7. Giờ nghiệp vụ Việt Nam (UTC+07:00).
QT-02: nạp ba hạng và ngưỡng do nhóm chọn trước khi ghi hội viên.
QT-03/07: nhập NgayBatDauYeuCau trên dòng bán gói nếu kích hoạt sau.
  Hóa đơn chờ -> ghi dòng -> đặt GiamGia và cập nhật GiamGiaPB từ v_RB_PhanBo
  -> ghi giao dịch thành công -> UPDATE trạng thái và ThanhToanLuc trong cùng giao dịch.
  Chốt hóa đơn tự cấp gói, trừ kho, cộng điểm và xét hạng. Dùng lại MaGD/MaThamChieu
  và MaSuDung cho cùng yêu cầu khi retry. Được xác nhận 0 đồng khi thực trả bằng 0.
QT-06: gọi usp_KiemKeTon để cập nhật số lượng thực tế và thời điểm kiểm kê theo chi nhánh, sản phẩm.
QT-07: gọi usp_XacNhanThanhToan để phân bổ giảm giá và chốt nguyên tử; lặp cùng MaGD không xuất kho lần hai.
QT-04: thêm user ứng dụng vào FitLife_CheckInWriter, gọi usp_GhiCheckIn,
  usp_CheckOut. Nhân viên có role FitLife_NhanVienHieuChinh gọi usp_HieuChinhCheckIn. Danh tính người dùng do ứng dụng xác thực.
QT-01: role FitLife_QuanLyDanhMuc tạo chi nhánh kèm dịch vụ qua usp_ThemChiNhanh.
QT-05: role FitLife_NguoiDung gửi đánh giá qua usp_DanhGiaPT với MaHV lấy từ phiên đã xác thực.
QT-08: đặt lịch chạy dbo.usp_RaSoatHang mỗi ngày theo giờ Việt Nam.
QT-09: với buổi dạy khác nơi công tác, ghi MaCNTinhHoaHong sau xác nhận của quản lý.
  Chính sách hoa hồng có hiệu lực đến hết ngày ghi; lương, hạng, công tác và gói
  dùng cận cuối mở. Gói chỉ theo lượt có HetHL = NULL.
Script chạy một lần trên database mới. Những phép kiểm tra liên bảng dùng SERIALIZABLE;
nếu SQL Server chọn giao dịch làm deadlock victim, thử lại toàn bộ cùng mã yêu cầu.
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
BEGIN TRY
BEGIN TRANSACTION;
-- RB-02,19,21,23,47,58
ALTER TABLE dbo.HOI_VIEN WITH CHECK ADD CONSTRAINT CK_RB_HoSo CHECK
    (LEN(LTRIM(HoTen)) > 0 AND LEN(LTRIM(SoDT)) > 0 AND LEN(LTRIM(CCCD)) > 0);

ALTER TABLE dbo.GOI_DICH_VU WITH CHECK ADD CONSTRAINT CK_RB_VeSpa CHECK
    (LoaiGoi <> N'VE_SPA_LE' OR (SoLuotQD IS NOT NULL AND SoLuotQD = 1));
ALTER TABLE dbo.GOI_DICH_VU WITH CHECK ADD CONSTRAINT CK_RB_LuotGoiGioiHan CHECK
    (LoaiGoi NOT IN (N'GIOI_HAN_BUOI',N'GIOI_HAN_LUOT') OR SoLuotQD IS NOT NULL);
ALTER TABLE dbo.LUOT_CHECK_IN WITH CHECK ADD CONSTRAINT CK_RB_ThietBi CHECK
    (ThietBi IS NOT NULL AND LEN(LTRIM(ThietBi)) > 0);
ALTER TABLE dbo.GIAO_DICH_THANH_TOAN WITH CHECK ADD CONSTRAINT CK_RB_HinhThuc CHECK
    (HinhThuc IN (N'TIEN_MAT', N'VNPAY', N'THE'));
ALTER TABLE dbo.HANG_HOI_VIEN WITH CHECK ADD CONSTRAINT CK_RB_NguongGold CHECK
    (UPPER(TenHang) <> N'GOLD' OR NguongChiTieu12Th > 0);

CREATE UNIQUE INDEX UX_RB_CheckInMo ON dbo.LUOT_CHECK_IN(MaHV) WHERE GioRa IS NULL;
CREATE UNIQUE INDEX UX_RB_ThuThanhCong ON dbo.GIAO_DICH_THANH_TOAN(MaHD) WHERE TrangThaiGD=N'THANH_CONG';
ALTER TABLE dbo.HANG_HOI_VIEN ADD CONSTRAINT CK_RB_TenHang CHECK
 (UPPER(TenHang) IN (N'SILVER',N'GOLD',N'PLATINUM'));
CREATE UNIQUE INDEX UX_RB_HangMo ON dbo.LICH_SU_HANG(MaHV) WHERE HieuLucDen IS NULL;
CREATE UNIQUE INDEX UX_RB_TenHang ON dbo.HANG_HOI_VIEN(TenHang);

-- v_RB_TienHoaDon
EXEC sys.sp_executesql N'CREATE OR ALTER VIEW dbo.v_RB_TienHoaDon AS
SELECT h.MaHD,h.MaHV,h.MaCN,h.TrangThaiHD,h.ThanhToanLuc,h.GiamGia,
       t.TongTruocGiam, CAST(t.TongTruocGiam AS decimal(35,2))-h.GiamGia AS ThucTra
FROM dbo.HOA_DON h
CROSS APPLY (SELECT COALESCE(SUM(c.SoLuong*c.DonGia),0) AS TongTruocGiam
             FROM dbo.CHI_TIET_HOA_DON c WHERE c.MaHD=h.MaHD) t;';

-- v_RB_DoanhThu
EXEC sys.sp_executesql N'CREATE OR ALTER VIEW dbo.v_RB_DoanhThu AS
-- RB-44,50,76: một dòng mỗi hóa đơn, tổng hợp theo MaCN và ThanhToanLuc.
SELECT MaHD,MaHV,MaCN,ThanhToanLuc,TongTruocGiam,GiamGia,ThucTra
FROM dbo.v_RB_TienHoaDon WHERE TrangThaiHD=N''DA_THANH_TOAN'';';

-- v_RB_PhanBo
EXEC sys.sp_executesql N'CREATE OR ALTER VIEW dbo.v_RB_PhanBo AS
-- RB-80: tính bằng xu (0,01 VND). Chia phần nguyên rồi cấp từng xu dư theo
-- phần dư giảm dần; SoDong phá hòa. Chỉ tính khi tổng tiền đủ bù giảm giá.
WITH dong AS (
 SELECT c.MaHD,c.SoDong,CONVERT(decimal(38,0),c.SoLuong*c.DonGia*100) AS tien,
        CONVERT(decimal(38,0),h.GiamGia*100) AS giam
 FROM dbo.CHI_TIET_HOA_DON c JOIN dbo.HOA_DON h ON h.MaHD=c.MaHD
), tong AS (
 SELECT *, SUM(tien) OVER(PARTITION BY MaHD) AS tong FROM dong
), chia AS (
 SELECT *, tien*giam AS tu, COALESCE(tien*giam % NULLIF(tong,0),0) AS du
 FROM tong WHERE giam<=tong
), san AS (
 SELECT *,CONVERT(decimal(38,0),COALESCE((tu-du)/NULLIF(tong,0),0)) AS xu FROM chia
), xephang AS (
 SELECT *,giam-SUM(xu) OVER(PARTITION BY MaHD) AS con,
        ROW_NUMBER() OVER(PARTITION BY MaHD ORDER BY du DESC,SoDong) AS stt FROM san
)
SELECT MaHD,SoDong,CAST(CAST(xu+CASE WHEN stt<=con THEN 1 ELSE 0 END AS decimal(16,0))
       *CAST(0.01 AS decimal(3,2)) AS decimal(16,2)) AS GiamGiaDung FROM xephang;';

-- fn_RB_Hang
EXEC sys.sp_executesql N'CREATE OR ALTER FUNCTION dbo.fn_RB_Hang(@Luc datetimeoffset(7))
RETURNS TABLE AS RETURN
SELECT hv.MaHV,t.ChiTieu12Th,hang.MaHang,hang.TenHang
FROM dbo.HOI_VIEN hv
CROSS APPLY (SELECT COALESCE(SUM(dt.ThucTra),0) AS ChiTieu12Th FROM dbo.v_RB_DoanhThu dt
 WHERE dt.MaHV=hv.MaHV AND dt.ThanhToanLuc>DATEADD(month,-12,@Luc) AND dt.ThanhToanLuc<=@Luc) t
OUTER APPLY (SELECT TOP (1) h.MaHang,h.TenHang FROM dbo.HANG_HOI_VIEN h
 WHERE UPPER(h.TenHang)=N''SILVER'' OR h.NguongChiTieu12Th<=t.ChiTieu12Th
 ORDER BY CASE UPPER(h.TenHang) WHEN N''PLATINUM'' THEN 1 WHEN N''GOLD'' THEN 2 ELSE 3 END) hang;';

-- v_RB_HangHienTai
EXEC sys.sp_executesql N'CREATE OR ALTER VIEW dbo.v_RB_HangHienTai AS
SELECT l.MaHV,l.MaHang,h.TenHang,l.HieuLucTu,l.ChiTieu12ThLucXet
FROM dbo.LICH_SU_HANG l JOIN dbo.HANG_HOI_VIEN h ON h.MaHang=l.MaHang
WHERE l.HieuLucTu<=SYSDATETIMEOFFSET() AND (l.HieuLucDen IS NULL OR l.HieuLucDen>SYSDATETIMEOFFSET());';

-- v_RB_Goi
EXEC sys.sp_executesql N'CREATE OR ALTER VIEW dbo.v_RB_Goi AS
SELECT m.*,c.MaGoi,h.MaHV,h.TrangThaiHD,h.ThanhToanLuc,g.MaDV,g.LoaiGoi,d.NhomSuDung
FROM dbo.GOI_DA_MUA m JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD=m.MaHD AND c.SoDong=m.SoDong
JOIN dbo.HOA_DON h ON h.MaHD=m.MaHD LEFT JOIN dbo.GOI_DICH_VU g ON g.MaGoi=c.MaGoi LEFT JOIN dbo.DICH_VU d ON d.MaDV=g.MaDV;';

-- v_RB_LuotGoi
EXEC sys.sp_executesql N'CREATE OR ALTER VIEW dbo.v_RB_LuotGoi AS
-- RB-18,32,33,34: mỗi lịch chưa hủy tính đúng một lần; PT không ghi thêm dòng sử dụng.
SELECT g.MaGoiMua,g.SoLuotMua, p.SoBuoiPT,u.SoLuotDaTru+f.SoLuotTuDo AS SoLuotDaTru
FROM dbo.GOI_DA_MUA g
CROSS APPLY (SELECT COUNT_BIG(*) AS SoBuoiPT FROM dbo.LICH_PT p
 WHERE p.MaGoiMua=g.MaGoiMua AND p.TrangThaiPT<>N''DA_HUY'') p
CROSS APPLY (SELECT COALESCE(SUM(CONVERT(bigint,s.SoLuotTru)),0) AS SoLuotDaTru
 FROM dbo.SU_DUNG_DICH_VU s WHERE s.MaGoiMua=g.MaGoiMua) u
CROSS APPLY (SELECT COUNT_BIG(*) AS SoLuotTuDo FROM dbo.CHECK_IN_TU_DO f WHERE f.MaGoiMua=g.MaGoiMua) f;';

-- usp_RB_KiemHoaDon
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_RB_KiemHoaDon AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
SELECT 1 FROM dbo.v_RB_TienHoaDon WHERE TrangThaiHD=N''DA_THANH_TOAN'' AND GiamGia>TongTruocGiam
    ) THROW 51045, N''RB-45: Giảm giá lớn hơn tổng tiền trước giảm.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.GIAO_DICH_THANH_TOAN g JOIN dbo.v_RB_TienHoaDon h ON h.MaHD=g.MaHD
    WHERE g.TrangThaiGD=N''THANH_CONG'' AND (g.SoTien<>h.ThucTra OR h.TrangThaiHD=N''DA_HUY'')
    ) THROW 51046, N''RB-46: Khoản thu thành công sai số tiền hoặc hóa đơn đã hủy.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.v_RB_DoanhThu h WHERE NOT EXISTS
    (SELECT 1 FROM dbo.GIAO_DICH_THANH_TOAN g WHERE g.MaHD=h.MaHD AND g.TrangThaiGD=N''THANH_CONG'')
    ) THROW 51049, N''RB-49: Hóa đơn đã thanh toán thiếu xác nhận thu.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.GIAO_DICH_THANH_TOAN g WHERE NOT EXISTS
    (SELECT 1 FROM dbo.CHI_TIET_HOA_DON c WHERE c.MaHD=g.MaHD)
    ) THROW 51054, N''RB-54: Hóa đơn đưa vào thanh toán phải có chi tiết.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.v_RB_PhanBo p JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD=p.MaHD AND c.SoDong=p.SoDong
    JOIN dbo.HOA_DON h ON h.MaHD=p.MaHD WHERE h.TrangThaiHD=N''DA_THANH_TOAN'' AND c.GiamGiaPB<>p.GiamGiaDung
    ) THROW 51080, N''RB-80: Phân bổ sai tỷ trọng. Xem v_RB_PhanBo trước khi chốt.'', 1;
END;';

-- usp_RB_KiemCapGoi
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_RB_KiemCapGoi AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
SELECT 1 FROM dbo.v_RB_Goi WHERE MaGoi IS NULL OR TrangThaiHD<>N''DA_THANH_TOAN''
    OR BatDauHL<CONVERT(date,SWITCHOFFSET(ThanhToanLuc,''+07:00''))
    ) THROW 51009, N''RB-09: Nguồn cấp gói, trạng thái thu hoặc ngày kích hoạt không hợp lệ.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.CHI_TIET_HOA_DON c JOIN dbo.HOA_DON h ON h.MaHD=c.MaHD
    WHERE c.MaGoi IS NOT NULL AND h.TrangThaiHD=N''DA_THANH_TOAN'' AND c.SoLuong<>
    (SELECT COUNT_BIG(*) FROM dbo.GOI_DA_MUA m WHERE m.MaHD=c.MaHD AND m.SoDong=c.SoDong)
    ) THROW 51010, N''RB-10: Số gói cấp khác số lượng bán.'', 1;
END;';

-- usp_RB_KiemDiem
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_RB_KiemDiem AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
SELECT 1 FROM dbo.v_RB_TienHoaDon h LEFT JOIN dbo.GIAO_DICH_DIEM d ON h.MaHD=d.MaHD
    WHERE (h.TrangThaiHD=N''DA_THANH_TOAN'' AND (d.MaHD IS NULL OR d.SoDiemCong<>((h.ThucTra-h.ThucTra%100000)/100000)))
       OR (h.TrangThaiHD<>N''DA_THANH_TOAN'' AND d.MaHD IS NOT NULL)
    ) THROW 51055, N''RB-55: Mỗi hóa đơn đã thu phải có đúng số điểm theo tiền thực trả.'', 1;
END;';

-- usp_RB_KiemQuyen
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_RB_KiemQuyen AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
SELECT 1 FROM dbo.v_RB_LuotGoi WHERE SoBuoiPT+SoLuotDaTru>SoLuotMua
    ) THROW 51018, N''RB-18: Gói không đủ buổi/lượt.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.SU_DUNG_DICH_VU s JOIN dbo.v_RB_Goi g ON g.MaGoiMua=s.MaGoiMua
    WHERE g.NhomSuDung<>''THEO_LUOT'' OR (g.LoaiGoi=N''VE_SPA_LE'' AND s.SoLuotTru<>1)
    ) THROW 51019, N''RB-19: Mỗi lần sử dụng vé Spa lẻ phải trừ một lượt.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.SU_DUNG_DICH_VU s JOIN dbo.v_RB_Goi g ON g.MaGoiMua=s.MaGoiMua
    WHERE s.ThoiDiem<g.ThanhToanLuc OR CONVERT(date,SWITCHOFFSET(s.ThoiDiem,''+07:00''))<g.BatDauHL OR CONVERT(date,SWITCHOFFSET(s.ThoiDiem,''+07:00''))>=g.HetHL
    ) THROW 51014, N''RB-14: Lần sử dụng ngoài hiệu lực gói.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.LICH_PT p JOIN dbo.v_RB_Goi g ON g.MaGoiMua=p.MaGoiMua
    WHERE p.TrangThaiPT=N''DA_DAT'' AND NOT EXISTS
      (SELECT 1 FROM dbo.CHI_NHANH_DICH_VU d WHERE d.MaCN=p.MaCNDienRa AND d.MaDV=g.MaDV
         AND d.TrangThaiCungCap=N''DANG_CUNG_CAP'')
    ) THROW 51015, N''RB-15: Chi nhánh chưa cung cấp dịch vụ của gói.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.CHECK_IN_TU_DO f JOIN dbo.LUOT_CHECK_IN i ON i.MaCheckIn=f.MaCheckIn
    JOIN dbo.v_RB_Goi g ON g.MaGoiMua=f.MaGoiMua
    WHERE i.GioVao<g.ThanhToanLuc OR g.NhomSuDung<>''TU_DO'' OR i.MaHV<>g.MaHV OR CONVERT(date,SWITCHOFFSET(i.GioVao,''+07:00''))<g.BatDauHL OR CONVERT(date,SWITCHOFFSET(i.GioVao,''+07:00''))>=g.HetHL
    ) THROW 51020, N''RB-20: Check-in tự do sai hội viên hoặc ngoài hạn gói.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.CHECK_IN_PT f JOIN dbo.LUOT_CHECK_IN i ON i.MaCheckIn=f.MaCheckIn
    JOIN dbo.LICH_PT p ON p.MaLichPT=f.MaLichPT JOIN dbo.v_RB_Goi g ON g.MaGoiMua=p.MaGoiMua
    WHERE i.GioVao<g.ThanhToanLuc OR i.MaHV<>g.MaHV OR i.MaCN<>p.MaCNDienRa OR p.TrangThaiPT=N''DA_HUY''
       OR CONVERT(date,SWITCHOFFSET(i.GioVao,''+07:00''))<>CONVERT(date,SWITCHOFFSET(p.BatDau,''+07:00'')) OR CONVERT(date,SWITCHOFFSET(i.GioVao,''+07:00''))<g.BatDauHL OR CONVERT(date,SWITCHOFFSET(i.GioVao,''+07:00''))>=g.HetHL
    ) THROW 51025, N''RB-25: Check-in PT sai chủ gói, chi nhánh, giờ hoặc lịch đã hủy.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.LICH_PT p JOIN dbo.NHAN_VIEN n ON n.MaNV=p.MaNVHLV WHERE n.CoChucNangHLV=0
    ) THROW 51026, N''RB-26: Người phụ trách lịch phải là HLV.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.LICH_PT p JOIN dbo.v_RB_Goi g ON g.MaGoiMua=p.MaGoiMua
    JOIN dbo.CHI_NHANH cn ON cn.MaCN=p.MaCNDienRa
    CROSS APPLY (SELECT REPLACE(cn.GioHoatDong,N'' '',N'''') AS gio) a
    CROSS APPLY (SELECT TRY_CONVERT(time(0),LEFT(a.gio,5)) AS mo,
                        TRY_CONVERT(time(0),RIGHT(a.gio,5)) AS dong) b
    CROSS APPLY (SELECT CONVERT(datetime2(0),SWITCHOFFSET(p.BatDau,''+07:00'')) AS bd,CONVERT(datetime2(0),SWITCHOFFSET(p.KetThuc,''+07:00'')) AS kt) t
    CROSS APPLY (SELECT CONVERT(datetime2(0),CONVERT(date,t.bd)) AS ngay) d
    CROSS APPLY (SELECT DATEADD(second,DATEDIFF(second,CAST(''00:00'' AS time),b.mo),d.ngay) AS mo,
                        DATEADD(second,DATEDIFF(second,CAST(''00:00'' AS time),b.dong),d.ngay) AS dong) m
    WHERE p.BatDau<g.ThanhToanLuc OR g.NhomSuDung<>''PT'' OR g.SoLuotMua IS NULL OR t.bd<CONVERT(datetime2,g.BatDauHL) OR t.kt>CONVERT(datetime2,g.HetHL)
    OR (p.TrangThaiPT=N''DA_DAT'' AND a.gio<>N''24/7'' AND (LEN(a.gio)<>11 OR SUBSTRING(a.gio,6,1)<>N''-'' OR b.mo IS NULL OR b.dong IS NULL
       OR NOT ((b.mo<b.dong AND t.bd>=m.mo AND t.kt<=m.dong)
         OR (b.mo>b.dong AND ((t.bd>=m.mo AND t.kt<=DATEADD(day,1,m.dong)) OR t.kt<=m.dong)))))
    ) THROW 51028, N''RB-28: Lịch vượt giờ mở cửa hoặc thời hạn gói. Dùng HH:mm-HH:mm hoặc 24/7.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.LICH_PT a JOIN dbo.LICH_PT b ON a.MaLichPT<b.MaLichPT
    AND a.BatDau<b.KetThuc AND b.BatDau<a.KetThuc
    JOIN dbo.v_RB_Goi ga ON ga.MaGoiMua=a.MaGoiMua JOIN dbo.v_RB_Goi gb ON gb.MaGoiMua=b.MaGoiMua
    WHERE a.TrangThaiPT<>N''DA_HUY'' AND b.TrangThaiPT<>N''DA_HUY'' AND (a.MaNVHLV=b.MaNVHLV OR ga.MaHV=gb.MaHV)
    ) THROW 51029, N''RB-29: Trùng giờ HLV hoặc hội viên (RB-29/30/36).'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.DANH_GIA_PT d JOIN dbo.LICH_PT p ON p.MaLichPT=d.MaLichPT
    WHERE p.TrangThaiPT<>N''HOAN_THANH'' OR d.ThoiDiemDG<p.KetThuc OR NOT EXISTS (SELECT 1 FROM dbo.CHECK_IN_PT i WHERE i.MaLichPT=p.MaLichPT)
    ) THROW 51037, N''RB-37: Đánh giá cần lịch hoàn thành và check-in đúng hội viên.'', 1;
END;';

-- usp_RB_KiemNhanSu
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_RB_KiemNhanSu AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
SELECT 1 FROM dbo.LICH_SU_CONG_TAC a JOIN dbo.LICH_SU_CONG_TAC b ON b.MaNV=a.MaNV AND b.BatDau>a.BatDau
    WHERE a.KetThuc IS NULL OR b.BatDau<a.KetThuc
    ) THROW 51063, N''RB-63: Khoảng hiệu lực chồng lấn trong LICH_SU_CONG_TAC.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.LICH_SU_LUONG a JOIN dbo.LICH_SU_LUONG b ON b.MaNV=a.MaNV AND b.HieuLucTu>a.HieuLucTu
    WHERE a.HieuLucDen IS NULL OR b.HieuLucTu<a.HieuLucDen
    ) THROW 51071, N''RB-71: Khoảng hiệu lực chồng lấn trong LICH_SU_LUONG.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.NV_CHINH_SACH_HOA_HONG a JOIN dbo.NV_CHINH_SACH_HOA_HONG b ON b.MaCN=a.MaCN AND b.HieuLucTu>a.HieuLucTu
    WHERE a.HieuLucDen IS NULL OR b.HieuLucTu<=a.HieuLucDen
    ) THROW 51075, N''RB-75: Khoảng hiệu lực chồng lấn trong NV_CHINH_SACH_HOA_HONG.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.LICH_PT p WHERE NOT EXISTS (SELECT 1 FROM dbo.LICH_SU_CONG_TAC t WHERE t.MaNV=p.MaNVHLV
    AND t.BatDau<=p.BatDau AND (t.KetThuc IS NULL OR t.KetThuc>p.BatDau))
    ) THROW 51067, N''RB-67: Thiếu phân công HLV tại ngày bắt đầu buổi.'', 1;
END;';

-- usp_RB_KiemHang
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_RB_KiemHang AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
SELECT 1 FROM dbo.HANG_HOI_VIEN p WHERE UPPER(p.TenHang)=N''PLATINUM'' AND NOT EXISTS
    (SELECT 1 FROM dbo.HANG_HOI_VIEN g WHERE UPPER(g.TenHang)=N''GOLD'' AND g.NguongChiTieu12Th<p.NguongChiTieu12Th)
    ) THROW 51059, N''RB-59: Platinum cần ngưỡng cao hơn Gold.'', 1;
    IF EXISTS (
SELECT 1 FROM dbo.LICH_SU_HANG a JOIN dbo.LICH_SU_HANG b ON a.MaHV=b.MaHV AND a.HieuLucTu<b.HieuLucTu
    WHERE a.HieuLucDen IS NULL OR b.HieuLucTu<a.HieuLucDen
    ) THROW 51060,N''QT-08: Các kỳ hạng của hội viên chồng lấn.'',1;
END;';

-- usp_RaSoatHang
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_RaSoatHang @Luc datetimeoffset(7)=NULL,@MaHV bigint=NULL AS
-- Gọi với mặc định mỗi ngày. Trigger chốt tiền truyền đúng hội viên và thời điểm thu.
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON; SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
 SET @Luc=COALESCE(@Luc,SWITCHOFFSET(SYSDATETIMEOFFSET(),''+07:00''));
 BEGIN TRY
  BEGIN TRANSACTION;
  IF (SELECT COUNT(*) FROM dbo.HANG_HOI_VIEN)<>3 THROW 51060,N''QT-08: Cấu hình đủ ba hạng trước khi xét.'',1;
  IF EXISTS (SELECT 1 FROM dbo.LICH_SU_HANG WHERE (@MaHV IS NULL OR MaHV=@MaHV) AND HieuLucTu>@Luc)
    THROW 51060,N''QT-08: Dữ liệu hồi tố cần đối soát các kỳ hạng phát sinh sau thời điểm này.'',1;
  SELECT f.MaHV,f.MaHang,f.ChiTieu12Th,l.HieuLucTu AS TuCu INTO #doi
  FROM dbo.fn_RB_Hang(@Luc) f JOIN dbo.HOI_VIEN hv ON hv.MaHV=f.MaHV
  LEFT JOIN dbo.LICH_SU_HANG l WITH (UPDLOCK,HOLDLOCK) ON l.MaHV=f.MaHV AND l.HieuLucDen IS NULL
  WHERE (@MaHV IS NULL OR f.MaHV=@MaHV) AND hv.NgayDangKy<=CONVERT(date,SWITCHOFFSET(@Luc,''+07:00''))
    AND (l.MaHang IS NULL OR f.MaHang<>l.MaHang OR (l.HieuLucTu=@Luc AND f.ChiTieu12Th<>l.ChiTieu12ThLucXet));
  UPDATE l SET HieuLucDen=@Luc FROM dbo.LICH_SU_HANG l JOIN #doi x ON x.MaHV=l.MaHV AND x.TuCu=l.HieuLucTu
  WHERE x.TuCu<@Luc;
  UPDATE l SET MaHang=x.MaHang,ChiTieu12ThLucXet=x.ChiTieu12Th FROM dbo.LICH_SU_HANG l
  JOIN #doi x ON x.MaHV=l.MaHV AND x.TuCu=l.HieuLucTu WHERE x.TuCu=@Luc;
  INSERT dbo.LICH_SU_HANG(MaHV,HieuLucTu,MaHang,ChiTieu12ThLucXet)
    SELECT MaHV,@Luc,MaHang,ChiTieu12Th FROM #doi WHERE TuCu IS NULL OR TuCu<@Luc;
  COMMIT;
 END TRY
 BEGIN CATCH
  IF XACT_STATE()<>0 ROLLBACK;
  THROW;
 END CATCH
END;';

-- TR_RB_DangKy
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_DangKy ON dbo.HOI_VIEN AFTER INSERT AS
BEGIN
 SET NOCOUNT ON;
 IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
 DECLARE @Silver bigint=(SELECT MaHang FROM dbo.HANG_HOI_VIEN WHERE UPPER(TenHang)=N''SILVER'');
 IF @Silver IS NULL THROW 51060,N''QT-02: Cấu hình hạng Silver trước khi đăng ký.'',1;
 INSERT dbo.LICH_SU_HANG(MaHV,HieuLucTu,MaHang,ChiTieu12ThLucXet)
 SELECT MaHV,TODATETIMEOFFSET(CONVERT(datetime2(7),NgayDangKy),''+07:00''),@Silver,0 FROM inserted;
END;';

-- TR_RB_HOA_DON
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_HOA_DON ON dbo.HOA_DON
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    IF EXISTS (SELECT 1 FROM inserted i LEFT JOIN deleted d ON d.MaHD=i.MaHD
       WHERE (d.MaHD IS NULL AND i.TrangThaiHD<>N''CHO_THANH_TOAN'')
          OR (d.TrangThaiHD=N''DA_HUY'' AND i.TrangThaiHD<>d.TrangThaiHD))
       THROW 51048,N''QT-07: Mở hóa đơn ở trạng thái chờ; hóa đơn đã hủy đã kết thúc.'',1;
    -- RB-51: khóa giá trị đã chốt, kể cả đổi mã hoặc xóa.
    IF EXISTS (SELECT MaHD,MaHV,MaCN,MaNVLap,NgayLap,TrangThaiHD,GiamGia,ThanhToanLuc
               FROM deleted WHERE TrangThaiHD=N''DA_THANH_TOAN''
               EXCEPT SELECT MaHD,MaHV,MaCN,MaNVLap,NgayLap,TrangThaiHD,GiamGia,ThanhToanLuc FROM inserted)
        THROW 51051,N''RB-51: Không được sửa hoặc xóa hóa đơn đã thanh toán.'',1;
    SELECT i.MaHD,i.MaHV,i.MaCN,CONVERT(date,SWITCHOFFSET(i.ThanhToanLuc,''+07:00'')) AS NgayMua,i.ThanhToanLuc
    INTO #rb_chot FROM inserted i LEFT JOIN deleted d ON d.MaHD=i.MaHD
    WHERE i.TrangThaiHD=N''DA_THANH_TOAN'' AND (d.MaHD IS NULL OR d.TrangThaiHD<>i.TrangThaiHD);
    EXEC dbo.usp_RB_KiemHoaDon;
    IF EXISTS (SELECT 1 FROM #rb_chot)
    BEGIN
        IF EXISTS (SELECT 1 FROM #rb_chot h JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD=h.MaHD
            LEFT JOIN dbo.KINH_DOANH_SAN_PHAM k ON k.MaCN=h.MaCN AND k.MaSP=c.MaSP
            WHERE c.MaSP IS NOT NULL AND (k.MaSP IS NULL OR k.TrangThaiSP<>N''DANG_KINH_DOANH''))
            THROW 51039,N''RB-39: Sản phẩm không được phép bán tại chi nhánh vào lúc xác nhận.'',1;
        IF EXISTS (SELECT 1 FROM #rb_chot h JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD=h.MaHD
            JOIN dbo.GOI_DICH_VU g ON g.MaGoi=c.MaGoi
            WHERE NOT EXISTS (SELECT 1 FROM dbo.CHI_NHANH_DICH_VU d WHERE d.MaCN=h.MaCN AND d.MaDV=g.MaDV
                  AND d.TrangThaiCungCap=N''DANG_CUNG_CAP''))
            THROW 51015,N''QT-03: Chi nhánh bán chưa cung cấp dịch vụ của gói.'',1;
        -- RB-41,52: chỉ xuất đúng một lần cho lần chuyển sang đã thanh toán.
        SELECT h.MaCN,c.MaSP,SUM(CONVERT(bigint,c.SoLuong)) AS CanXuat INTO #rb_xuat
        FROM #rb_chot h JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD=h.MaHD
        WHERE c.MaSP IS NOT NULL GROUP BY h.MaCN,c.MaSP;
        DECLARE @SoMatHang bigint=(SELECT COUNT_BIG(*) FROM #rb_xuat);
        UPDATE k SET SoLuongTon=k.SoLuongTon-x.CanXuat,CapNhatLuc=SYSDATETIMEOFFSET()
        FROM dbo.TON_KHO k JOIN #rb_xuat x ON x.MaCN=k.MaCN AND x.MaSP=k.MaSP
        WHERE k.SoLuongTon>=x.CanXuat;
        IF ROWCOUNT_BIG()<>@SoMatHang THROW 51041,N''RB-41: Thiếu dòng tồn kho hoặc không đủ số lượng bán.'',1;
        -- RB-08/09/10/12/16: chụp quyền lợi và sinh đủ số gói của cả lô.
        DECLARE @MaCuoi bigint=(SELECT COALESCE(MAX(MaGoiMua),0) FROM dbo.GOI_DA_MUA WITH (UPDLOCK,HOLDLOCK));
        ;WITH goi AS (
            SELECT c.MaHD,c.SoDong,c.SoLuong,COALESCE(c.NgayBatDauYeuCau,h.NgayMua) AS NgayMua,g.ThoiHan,g.SoLuotQD,1 AS stt
            FROM #rb_chot h JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD=h.MaHD
            JOIN dbo.GOI_DICH_VU g ON g.MaGoi=c.MaGoi
            UNION ALL SELECT MaHD,SoDong,SoLuong,NgayMua,ThoiHan,SoLuotQD,stt+1 FROM goi WHERE stt<SoLuong
        )
        INSERT dbo.GOI_DA_MUA(MaGoiMua,MaHD,SoDong,BatDauHL,HetHL,SoLuotMua)
        SELECT @MaCuoi+ROW_NUMBER() OVER(ORDER BY MaHD,SoDong,stt),MaHD,SoDong,NgayMua,
               DATEADD(day,ThoiHan,NgayMua),SoLuotQD FROM goi OPTION (MAXRECURSION 0);
        INSERT dbo.GIAO_DICH_DIEM(MaHD,SoDiemCong,ThoiDiemGhiNhan)
        SELECT h.MaHD,CONVERT(bigint,((t.ThucTra-t.ThucTra%100000)/100000)),h.ThanhToanLuc
        FROM #rb_chot h JOIN dbo.v_RB_TienHoaDon t ON h.MaHD=t.MaHD;
        DECLARE @hv bigint,@luc datetimeoffset(7);
        DECLARE ky CURSOR LOCAL FAST_FORWARD FOR SELECT DISTINCT MaHV,ThanhToanLuc FROM #rb_chot ORDER BY ThanhToanLuc,MaHV;
        OPEN ky;
        FETCH NEXT FROM ky INTO @hv,@luc;
        WHILE @@FETCH_STATUS=0
        BEGIN
          EXEC dbo.usp_RaSoatHang @Luc=@luc,@MaHV=@hv;
          FETCH NEXT FROM ky INTO @hv,@luc;
        END;
        CLOSE ky;
        DEALLOCATE ky;
    END;
    EXEC dbo.usp_RB_KiemCapGoi;
    EXEC dbo.usp_RB_KiemDiem;
    EXEC dbo.usp_RB_KiemHang;
END;';

-- TR_RB_CHI_TIET_HOA_DON
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_CHI_TIET_HOA_DON ON dbo.CHI_TIET_HOA_DON
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    IF EXISTS (SELECT 1 FROM (SELECT MaHD FROM inserted UNION SELECT MaHD FROM deleted) x
        JOIN dbo.HOA_DON h ON h.MaHD=x.MaHD WHERE h.TrangThaiHD=N''DA_THANH_TOAN'')
        THROW 51051,N''RB-51: Chi tiết hóa đơn đã chốt.'',1;
    -- RB-07: chỉ so danh mục khi bán mới, đổi mặt hàng, đổi hóa đơn hoặc sửa giá.
    IF EXISTS (SELECT 1 FROM inserted i LEFT JOIN deleted d ON d.MaHD=i.MaHD AND d.SoDong=i.SoDong
        JOIN dbo.HOA_DON h ON h.MaHD=i.MaHD
        LEFT JOIN dbo.GOI_DICH_VU g ON g.MaGoi=i.MaGoi
        LEFT JOIN dbo.KINH_DOANH_SAN_PHAM k ON k.MaCN=h.MaCN AND k.MaSP=i.MaSP
        WHERE (d.MaHD IS NULL OR EXISTS (SELECT i.MaSP,i.MaGoi,i.DonGia EXCEPT SELECT d.MaSP,d.MaGoi,d.DonGia))
          AND ((i.MaSP IS NOT NULL AND k.TrangThaiSP<>N''DANG_KINH_DOANH'') OR COALESCE(g.Gia,k.Gia) IS NULL OR i.DonGia<>COALESCE(g.Gia,k.Gia)))
        THROW 51007,N''RB-07: Đơn giá phải khớp giá bán tại chi nhánh khi ghi dòng.'',1;
    EXEC dbo.usp_RB_KiemHoaDon;
END;';

-- TR_RB_GIAO_DICH_THANH_TOAN
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_GIAO_DICH_THANH_TOAN ON dbo.GIAO_DICH_THANH_TOAN
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    IF EXISTS (SELECT d.MaGD,d.MaHD,d.HinhThuc,d.TrangThaiGD,d.SoTien,d.MaThamChieu
        FROM deleted d JOIN dbo.HOA_DON h ON h.MaHD=d.MaHD
        WHERE d.TrangThaiGD=N''THANH_CONG'' AND h.TrangThaiHD=N''DA_THANH_TOAN''
        EXCEPT SELECT MaGD,MaHD,HinhThuc,TrangThaiGD,SoTien,MaThamChieu FROM inserted)
        THROW 51049,N''RB-49/51: Không thể thay đổi xác nhận thu đã chốt.'',1;
    EXEC dbo.usp_RB_KiemHoaDon;
END;';

-- TR_RB_GOI_DA_MUA
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_GOI_DA_MUA ON dbo.GOI_DA_MUA
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    IF EXISTS (SELECT MaGoiMua,MaHD,SoDong,BatDauHL,HetHL,SoLuotMua FROM deleted
        EXCEPT SELECT MaGoiMua,MaHD,SoDong,BatDauHL,HetHL,SoLuotMua FROM inserted)
        THROW 51008,N''RB-08: Quyền lợi đã cấp là dữ liệu tại thời điểm bán.'',1;
    EXEC dbo.usp_RB_KiemCapGoi;
    EXEC dbo.usp_RB_KiemQuyen;
END;';

-- TR_RB_GIAO_DICH_DIEM
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_GIAO_DICH_DIEM ON dbo.GIAO_DICH_DIEM
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    EXEC dbo.usp_RB_KiemDiem;
END;';

-- TR_RB_LICH_PT
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_LICH_PT ON dbo.LICH_PT
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.MaLichPT=i.MaLichPT
       WHERE d.TrangThaiPT=N''DA_DAT'' AND i.TrangThaiPT=N''HOAN_THANH'' AND NOT EXISTS
       (SELECT 1 FROM dbo.CHECK_IN_PT c WHERE c.MaLichPT=i.MaLichPT))
       THROW 51035,N''QT-05: Xác minh hội viên đã tham gia trước khi hoàn thành lịch.'',1;
    IF EXISTS (SELECT 1 FROM inserted i LEFT JOIN deleted d ON i.MaLichPT=d.MaLichPT WHERE
       (d.MaLichPT IS NULL AND i.TrangThaiPT<>N''DA_DAT'') OR
       (d.MaLichPT IS NOT NULL AND (i.MaNVHLV<>d.MaNVHLV OR i.BatDau<>d.BatDau OR i.KetThuc<>d.KetThuc
          OR i.MaCNDienRa<>d.MaCNDienRa OR i.MaGoiMua<>d.MaGoiMua)) OR
       (d.TrangThaiPT=N''DA_DAT'' AND i.TrangThaiPT=N''HOAN_THANH'' AND i.KetThuc>SYSDATETIMEOFFSET()))
        THROW 51035,N''QT-05: Tạo lịch đã đặt, đổi lịch bằng hủy/đặt mới, hoàn thành sau giờ kết thúc.'',1;
    IF EXISTS (SELECT 1 FROM deleted d WHERE NOT EXISTS (SELECT 1 FROM inserted i WHERE i.MaLichPT=d.MaLichPT))
        THROW 51035,N''QT-05: Dùng trạng thái hủy để giữ lịch sử.'',1;
    IF UPDATE(MaLichPT) AND EXISTS (SELECT 1 FROM deleted)
        THROW 51035,N''Giữ nguyên mã lịch khi cập nhật.'',1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.MaLichPT=i.MaLichPT
        WHERE i.TrangThaiPT<>d.TrangThaiPT AND d.TrangThaiPT<>N''DA_DAT'')
        THROW 51035,N''RB-35: Chỉ lịch đã đặt mới được chuyển trạng thái.'',1;
    EXEC dbo.usp_RB_KiemQuyen;
    EXEC dbo.usp_RB_KiemNhanSu;
END;';

-- TR_RB_CHECK_IN_TU_DO
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_CHECK_IN_TU_DO ON dbo.CHECK_IN_TU_DO
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    IF EXISTS (SELECT 1 FROM (SELECT l.MaCN,i.MaGoiMua FROM inserted i JOIN dbo.LUOT_CHECK_IN l ON l.MaCheckIn=i.MaCheckIn) x
       JOIN dbo.v_RB_Goi g ON g.MaGoiMua=x.MaGoiMua WHERE NOT EXISTS (
       SELECT 1 FROM dbo.CHI_NHANH_DICH_VU d WHERE d.MaDV=g.MaDV AND d.MaCN=x.MaCN AND d.TrangThaiCungCap=N''DANG_CUNG_CAP''))
       THROW 51015,N''RB-15: Chi nhánh chưa cung cấp dịch vụ khi ghi nhận sử dụng.'',1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.CHECK_IN_PT p ON p.MaCheckIn=i.MaCheckIn)
        THROW 51022,N''RB-22: Một lượt chỉ có một loại check-in.'',1;
    EXEC dbo.usp_RB_KiemQuyen;
END;';

-- TR_RB_CHECK_IN_PT
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_CHECK_IN_PT ON dbo.CHECK_IN_PT
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.LICH_PT p ON p.MaLichPT=i.MaLichPT WHERE p.TrangThaiPT<>N''DA_DAT'')
        THROW 51020,N''QT-04: Lượt vào PT mới cần một lịch đang ở trạng thái đã đặt.'',1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.CHECK_IN_TU_DO f ON f.MaCheckIn=i.MaCheckIn)
        THROW 51022,N''RB-22: Một lượt chỉ có một loại check-in.'',1;
    EXEC dbo.usp_RB_KiemQuyen;
END;';

-- TR_RB_SU_DUNG_DICH_VU
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_SU_DUNG_DICH_VU ON dbo.SU_DUNG_DICH_VU
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    IF EXISTS (SELECT 1 FROM (SELECT i.MaCN,i.MaGoiMua FROM inserted i) x
       JOIN dbo.v_RB_Goi g ON g.MaGoiMua=x.MaGoiMua WHERE NOT EXISTS (
       SELECT 1 FROM dbo.CHI_NHANH_DICH_VU d WHERE d.MaDV=g.MaDV AND d.MaCN=x.MaCN AND d.TrangThaiCungCap=N''DANG_CUNG_CAP''))
       THROW 51015,N''RB-15: Chi nhánh chưa cung cấp dịch vụ khi ghi nhận sử dụng.'',1;
    EXEC dbo.usp_RB_KiemQuyen;
END;';

-- usp_ThemChiNhanh
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_ThemChiNhanh @MaCN bigint,@TenCN nvarchar(255),
 @DiaChi nvarchar(255),@SoDT varchar(25),@GioHoatDong nvarchar(255),@SucChua int,@MaDVDauTien bigint AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 BEGIN TRY
  BEGIN TRANSACTION;
  INSERT dbo.CHI_NHANH(MaCN,TenCN,DiaChi,SoDT,GioHoatDong,SucChua)
    VALUES (@MaCN,@TenCN,@DiaChi,@SoDT,@GioHoatDong,@SucChua);
  INSERT dbo.CHI_NHANH_DICH_VU(MaCN,MaDV,TrangThaiCungCap) VALUES (@MaCN,@MaDVDauTien,N''DANG_CUNG_CAP'');
  COMMIT;
 END TRY
 BEGIN CATCH
  IF XACT_STATE()<>0 ROLLBACK;
  THROW;
 END CATCH
END;';

-- TR_RB_CHI_NHANH_DICH_VU
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_CHI_NHANH_DICH_VU ON dbo.CHI_NHANH_DICH_VU
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    IF EXISTS (SELECT 1 FROM deleted d JOIN dbo.CHI_NHANH c ON c.MaCN=d.MaCN WHERE NOT EXISTS
     (SELECT 1 FROM dbo.CHI_NHANH_DICH_VU v WHERE v.MaCN=c.MaCN))
     THROW 51101,N''BR-01: Chi nhánh cần ít nhất một dòng danh mục dịch vụ.'',1;
    EXEC dbo.usp_RB_KiemQuyen;
END;';

-- TR_RB_LUOT_CHECK_IN
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_LUOT_CHECK_IN ON dbo.LUOT_CHECK_IN
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    EXEC dbo.usp_RB_KiemQuyen;
END;';

-- TR_RB_DANH_GIA_PT
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_DANH_GIA_PT ON dbo.DANH_GIA_PT
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    EXEC dbo.usp_RB_KiemQuyen;
END;';

-- TR_RB_CHI_NHANH
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_CHI_NHANH ON dbo.CHI_NHANH
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    EXEC dbo.usp_RB_KiemQuyen;
END;';

-- TR_RB_DICH_VU
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_DICH_VU ON dbo.DICH_VU AFTER UPDATE AS
BEGIN
 SET NOCOUNT ON; SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
 IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.MaDV=i.MaDV JOIN dbo.v_RB_Goi m ON m.MaDV=i.MaDV
    WHERE i.NhomSuDung<>d.NhomSuDung) THROW 51008,N''Dịch vụ đã bán phải giữ nhóm quyền lợi.'',1;
END;';

-- TR_RB_GOI_DICH_VU
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_GOI_DICH_VU ON dbo.GOI_DICH_VU
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON i.MaGoi=d.MaGoi
      JOIN dbo.v_RB_Goi m ON m.MaGoi=i.MaGoi WHERE i.MaDV<>d.MaDV OR i.LoaiGoi<>d.LoaiGoi)
      THROW 51008,N''RB-08: Tạo mã gói khác khi đổi dịch vụ/loại của gói đã bán.'',1;
    EXEC dbo.usp_RB_KiemQuyen;
END;';

-- TR_RB_NHAN_VIEN
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_NHAN_VIEN ON dbo.NHAN_VIEN
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    EXEC dbo.usp_RB_KiemQuyen;
END;';

-- TR_RB_LICH_SU_CONG_TAC
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_LICH_SU_CONG_TAC ON dbo.LICH_SU_CONG_TAC
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    EXEC dbo.usp_RB_KiemNhanSu;
END;';

-- TR_RB_LICH_SU_LUONG
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_LICH_SU_LUONG ON dbo.LICH_SU_LUONG
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    EXEC dbo.usp_RB_KiemNhanSu;
END;';

-- TR_RB_NV_CHINH_SACH_HOA_HONG
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_NV_CHINH_SACH_HOA_HONG ON dbo.NV_CHINH_SACH_HOA_HONG
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    EXEC dbo.usp_RB_KiemNhanSu;
END;';

-- TR_RB_HANG_HOI_VIEN
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_HANG_HOI_VIEN ON dbo.HANG_HOI_VIEN
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    EXEC dbo.usp_RB_KiemHang;
END;';

-- TR_RB_LICH_SU_HANG
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_LICH_SU_HANG ON dbo.LICH_SU_HANG
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
    IF EXISTS (SELECT 1 FROM inserted i LEFT JOIN deleted d ON d.MaHV=i.MaHV AND d.HieuLucTu=i.HieuLucTu
       CROSS APPLY dbo.fn_RB_Hang(i.HieuLucTu) f WHERE f.MaHV=i.MaHV
       AND (d.MaHV IS NULL OR d.MaHang<>i.MaHang OR d.ChiTieu12ThLucXet<>i.ChiTieu12ThLucXet)
       AND (f.MaHang<>i.MaHang OR f.ChiTieu12Th<>i.ChiTieu12ThLucXet))
       THROW 51057,N''QT-08: Sai hạng hoặc chi tiêu ghi nhận tại thời điểm xét.'',1;
    EXEC dbo.usp_RB_KiemHang;
END;';

-- usp_XacNhanThanhToan
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_XacNhanThanhToan
 @MaHD bigint,@MaGD bigint,@HinhThuc nvarchar(60),@SoTien numeric(16,2),
 @ThanhToanLuc datetimeoffset(0),@MaThamChieu nvarchar(255)=NULL AS
-- QT-07. Caller chỉ gọi sau khi xác minh khoản thu. Cho phép tạo mới hoặc xác nhận lần thử đang chờ.
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON; SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
 BEGIN TRY
  BEGIN TRANSACTION;
  DECLARE @TrangThai nvarchar(255);
  SELECT @TrangThai=TrangThaiHD FROM dbo.HOA_DON WITH (UPDLOCK,HOLDLOCK) WHERE MaHD=@MaHD;
  IF @TrangThai IS NULL OR @TrangThai=N''DA_HUY'' THROW 51048,N''Hóa đơn không tồn tại hoặc đã hủy.'',1;
  IF @TrangThai=N''DA_THANH_TOAN''
  BEGIN
   IF NOT EXISTS (SELECT 1 FROM dbo.GIAO_DICH_THANH_TOAN WHERE MaGD=@MaGD AND MaHD=@MaHD
     AND HinhThuc=@HinhThuc AND SoTien=@SoTien AND TrangThaiGD=N''THANH_CONG''
     AND (MaThamChieu=@MaThamChieu OR (MaThamChieu IS NULL AND @MaThamChieu IS NULL)))
     THROW 51052,N''Hóa đơn đã được chốt bằng giao dịch khác.'',1;
   COMMIT;
   RETURN;
  END;
  UPDATE c SET GiamGiaPB=p.GiamGiaDung FROM dbo.CHI_TIET_HOA_DON c
   JOIN dbo.v_RB_PhanBo p ON p.MaHD=c.MaHD AND p.SoDong=c.SoDong
   WHERE c.MaHD=@MaHD AND c.GiamGiaPB<>p.GiamGiaDung;
  IF EXISTS (SELECT 1 FROM dbo.GIAO_DICH_THANH_TOAN WHERE MaGD=@MaGD)
  BEGIN
   UPDATE dbo.GIAO_DICH_THANH_TOAN SET TrangThaiGD=N''THANH_CONG'',MaThamChieu=@MaThamChieu
   WHERE MaGD=@MaGD AND MaHD=@MaHD AND HinhThuc=@HinhThuc AND SoTien=@SoTien
    AND TrangThaiGD IN (N''CHO_XU_LY'',N''THANH_CONG'') AND (MaThamChieu IS NULL OR MaThamChieu=@MaThamChieu);
   IF @@ROWCOUNT<>1 THROW 51052,N''Mã giao dịch đã dùng cho thông tin xác nhận khác.'',1;
  END
  ELSE INSERT dbo.GIAO_DICH_THANH_TOAN(MaGD,MaHD,HinhThuc,TrangThaiGD,SoTien,MaThamChieu)
   VALUES(@MaGD,@MaHD,@HinhThuc,N''THANH_CONG'',@SoTien,@MaThamChieu);
  UPDATE dbo.HOA_DON SET TrangThaiHD=N''DA_THANH_TOAN'',ThanhToanLuc=@ThanhToanLuc WHERE MaHD=@MaHD;
  COMMIT;
 END TRY
 BEGIN CATCH
  IF XACT_STATE()<>0 ROLLBACK;
  THROW;
 END CATCH
END;';

-- usp_GhiCheckIn
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_GhiCheckIn
 @MaCheckIn bigint,@MaHV bigint,@MaCN bigint,@GioVao datetimeoffset(0),@ThietBi nvarchar(255),
 @MaGoiMua bigint=NULL,@MaLichPT bigint=NULL
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF (@MaGoiMua IS NULL AND @MaLichPT IS NULL) OR (@MaGoiMua IS NOT NULL AND @MaLichPT IS NOT NULL)
    THROW 51022,N''RB-22: Chọn đúng một trong MaGoiMua và MaLichPT.'',1;
 BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.LUOT_CHECK_IN(MaCheckIn,MaHV,MaCN,GioVao,ThietBi) VALUES (@MaCheckIn,@MaHV,@MaCN,@GioVao,@ThietBi);
    IF @MaGoiMua IS NOT NULL INSERT dbo.CHECK_IN_TU_DO(MaCheckIn,MaGoiMua) VALUES (@MaCheckIn,@MaGoiMua);
    ELSE INSERT dbo.CHECK_IN_PT(MaCheckIn,MaLichPT) VALUES (@MaCheckIn,@MaLichPT);
    COMMIT;
 END TRY
 BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
 END CATCH
END;';

IF DATABASE_PRINCIPAL_ID(N'FitLife_CheckInWriter') IS NULL CREATE ROLE FitLife_CheckInWriter;
DENY INSERT,DELETE ON dbo.LUOT_CHECK_IN TO FitLife_CheckInWriter;
DENY INSERT,UPDATE,DELETE ON dbo.CHECK_IN_TU_DO TO FitLife_CheckInWriter;
DENY INSERT,UPDATE,DELETE ON dbo.CHECK_IN_PT TO FitLife_CheckInWriter;
GRANT EXECUTE ON dbo.usp_GhiCheckIn TO FitLife_CheckInWriter;
DENY UPDATE ON dbo.LUOT_CHECK_IN TO FitLife_CheckInWriter;
-- Ví dụ sau khi tạo user: ALTER ROLE FitLife_CheckInWriter ADD MEMBER [TenUserUngDung];

-- usp_DanhGiaPT
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_DanhGiaPT @MaHV bigint,@MaLichPT bigint,@SoSao int,@NhanXet nvarchar(max)=NULL AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 INSERT dbo.DANH_GIA_PT(MaLichPT,SoSao,NhanXet,ThoiDiemDG)
 SELECT p.MaLichPT,@SoSao,@NhanXet,SYSDATETIMEOFFSET() FROM dbo.LICH_PT p
 JOIN dbo.v_RB_Goi g ON g.MaGoiMua=p.MaGoiMua WHERE p.MaLichPT=@MaLichPT AND g.MaHV=@MaHV;
 IF @@ROWCOUNT<>1 THROW 51037,N''RB-37: Hội viên gửi đánh giá phải sở hữu lịch.'',1;
END;';

-- usp_CheckOut
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_CheckOut @MaHV bigint,@MaCN bigint,@GioRa datetimeoffset(0) AS
BEGIN
 SET NOCOUNT ON;
 IF @GioRa IS NULL THROW 51024,N''Phải có giờ ra.'',1;
 UPDATE dbo.LUOT_CHECK_IN SET GioRa=@GioRa WHERE MaHV=@MaHV AND MaCN=@MaCN AND GioRa IS NULL;
 IF @@ROWCOUNT<>1 THROW 51024,N''Không có lượt đang mở của hội viên tại chi nhánh này.'',1;
END;';

-- usp_HieuChinhCheckIn
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_HieuChinhCheckIn
 @MaCheckIn bigint,@GioVao datetimeoffset(0),@GioRa datetimeoffset(0),@MaNVSua bigint,@LyDo nvarchar(max) AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF NULLIF(LTRIM(RTRIM(@LyDo)),N'''') IS NULL THROW 51024,N''Hiệu chỉnh cần lý do.'',1;
 BEGIN TRY
  BEGIN TRANSACTION;
  UPDATE dbo.LUOT_CHECK_IN SET GioVao=@GioVao,GioRa=@GioRa WHERE MaCheckIn=@MaCheckIn;
  IF @@ROWCOUNT<>1 THROW 51024,N''Không tìm thấy lượt cần chỉnh.'',1;
  INSERT dbo.NHAT_KY_SUA_CHECK_IN(MaCheckIn,LanSua,MaNVSua,SuaLuc,LyDo)
  SELECT @MaCheckIn,COALESCE(MAX(LanSua),0)+1,@MaNVSua,SYSDATETIMEOFFSET(),@LyDo
  FROM dbo.NHAT_KY_SUA_CHECK_IN WITH (UPDLOCK,HOLDLOCK) WHERE MaCheckIn=@MaCheckIn;
  COMMIT;
 END TRY
 BEGIN CATCH
  IF XACT_STATE()<>0 ROLLBACK;
  THROW;
 END CATCH
END;';
GRANT EXECUTE ON dbo.usp_CheckOut TO FitLife_CheckInWriter;
IF DATABASE_PRINCIPAL_ID(N'FitLife_NhanVienHieuChinh') IS NULL CREATE ROLE FitLife_NhanVienHieuChinh;
GRANT EXECUTE ON dbo.usp_HieuChinhCheckIn TO FitLife_NhanVienHieuChinh;
IF DATABASE_PRINCIPAL_ID(N'FitLife_NguoiDung') IS NULL CREATE ROLE FitLife_NguoiDung;
DENY INSERT,UPDATE,DELETE ON dbo.DANH_GIA_PT TO FitLife_NguoiDung;
GRANT EXECUTE ON dbo.usp_DanhGiaPT TO FitLife_NguoiDung;
IF DATABASE_PRINCIPAL_ID(N'FitLife_QuanLyDanhMuc') IS NULL CREATE ROLE FitLife_QuanLyDanhMuc;
DENY INSERT ON dbo.CHI_NHANH TO FitLife_QuanLyDanhMuc;
GRANT EXECUTE ON dbo.usp_ThemChiNhanh TO FitLife_QuanLyDanhMuc;

-- usp_DieuChuyenLienTuc
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_DieuChuyenLienTuc @MaNV bigint,@MaCNMoi bigint,@Ngay datetimeoffset(0) AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON; SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
 BEGIN TRY
   BEGIN TRANSACTION;
   DECLARE @Cu datetimeoffset(0);
   SELECT @Cu=BatDau FROM dbo.LICH_SU_CONG_TAC WITH (UPDLOCK,HOLDLOCK)
   WHERE MaNV=@MaNV AND KetThuc IS NULL AND BatDau<@Ngay AND MaCN<>@MaCNMoi;
   IF @@ROWCOUNT<>1 THROW 51065,N''RB-65: Không tìm được một phân công mở để điều chuyển.'',1;
   -- Cùng một lệnh để các buổi PT tương lai luôn thấy phân công nối tiếp.
   MERGE dbo.LICH_SU_CONG_TAC WITH (HOLDLOCK) AS t
   USING (VALUES (@Cu),(@Ngay)) AS s(BatDau)
   ON t.MaNV=@MaNV AND t.BatDau=s.BatDau
   WHEN MATCHED AND s.BatDau=@Cu THEN UPDATE SET KetThuc=@Ngay
   WHEN NOT MATCHED BY TARGET AND s.BatDau=@Ngay THEN
     INSERT (MaNV,BatDau,MaCN) VALUES (@MaNV,@Ngay,@MaCNMoi);
   COMMIT;
 END TRY
 BEGIN CATCH
   IF XACT_STATE()<>0 ROLLBACK;
   THROW;
 END CATCH
END;';

-- v_RB_CongTacHienTai
EXEC sys.sp_executesql N'CREATE OR ALTER VIEW dbo.v_RB_CongTacHienTai AS
-- RB-66: schema không có cờ đang làm việc; chỉ xét những phân công còn hiệu lực.
SELECT MaNV,MaCN,BatDau,KetThuc FROM dbo.LICH_SU_CONG_TAC
WHERE BatDau<=SYSDATETIMEOFFSET() AND (KetThuc IS NULL OR KetThuc>SYSDATETIMEOFFSET());';

-- usp_LuongApDung
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_LuongApDung @MaNV bigint,@Ngay date AS
BEGIN
 SET NOCOUNT ON;
 DECLARE @Luong decimal(16,2);
 SELECT @Luong=LuongCoBan FROM dbo.LICH_SU_LUONG WHERE MaNV=@MaNV
   AND HieuLucTu<=@Ngay AND (HieuLucDen IS NULL OR HieuLucDen>@Ngay);
 IF @@ROWCOUNT<>1 THROW 51072,N''RB-72: Không xác định được duy nhất lương tại ngày tính.'',1;
 SELECT @Luong AS LuongCoBan;
END;';

-- usp_HoaHongPTThang
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_HoaHongPTThang @Thang date AS
-- QT-09 / RB-67 đến RB-73.
BEGIN
 SET NOCOUNT ON;
 DECLARE @Tu date=DATEFROMPARTS(YEAR(@Thang),MONTH(@Thang),1);
 SELECT p.MaNVHLV,p.MaCNDienRa,cs.MucTienMoiBuoi INTO #buoi
 FROM dbo.LICH_PT p JOIN dbo.LICH_SU_CONG_TAC t ON t.MaNV=p.MaNVHLV AND t.BatDau<=p.BatDau
 AND (t.KetThuc IS NULL OR t.KetThuc>p.BatDau)
 LEFT JOIN dbo.NV_CHINH_SACH_HOA_HONG cs ON cs.MaCN=CASE WHEN t.MaCN=p.MaCNDienRa THEN t.MaCN WHEN p.MaCNTinhHoaHong IN (t.MaCN,p.MaCNDienRa) THEN p.MaCNTinhHoaHong END
 AND cs.HieuLucTu<=CONVERT(date,SWITCHOFFSET(p.BatDau,''+07:00'')) AND (cs.HieuLucDen IS NULL OR cs.HieuLucDen>=CONVERT(date,SWITCHOFFSET(p.BatDau,''+07:00'')))
 WHERE p.TrangThaiPT=N''HOAN_THANH'' AND CONVERT(date,SWITCHOFFSET(p.BatDau,''+07:00''))>=@Tu AND CONVERT(date,SWITCHOFFSET(p.BatDau,''+07:00''))<DATEADD(month,1,@Tu);
 IF EXISTS (SELECT 1 FROM #buoi WHERE MucTienMoiBuoi IS NULL)
    THROW 51073,N''RB-73: Thiếu xác nhận chi nhánh hoặc chính sách hoa hồng có hiệu lực cho buổi đã hoàn thành.'',1;
 SELECT MaNVHLV,MaCNDienRa,COUNT_BIG(*) AS SoBuoi,SUM(MucTienMoiBuoi) AS HoaHongThang FROM #buoi GROUP BY MaNVHLV,MaCNDienRa;
END;';

-- fn_RB_LapDay
EXEC sys.sp_executesql N'CREATE OR ALTER FUNCTION dbo.fn_RB_LapDay(@MaCN bigint,@Tu datetimeoffset(0),@Den datetimeoffset(0))
RETURNS TABLE AS RETURN
-- RB-77/79: chia khung tại mọi mốc vào/ra, mỗi hội viên chỉ đếm một lần ở từng đoạn.
WITH hienTai AS (SELECT SWITCHOFFSET(SYSDATETIMEOFFSET(),''+07:00'') AS luc),
 chatLuong AS (SELECT COUNT_BIG(*) AS SoLuotMoCanXacMinh FROM dbo.LUOT_CHECK_IN i CROSS JOIN hienTai h
    WHERE i.MaCN=@MaCN AND i.GioRa IS NULL AND i.GioVao<@Den
    AND CONVERT(date,SWITCHOFFSET(i.GioVao,''+07:00''))<CONVERT(date,h.luc)),
 moc AS (
 SELECT @Tu AS ts UNION SELECT @Den UNION SELECT GioVao FROM dbo.LUOT_CHECK_IN
 WHERE MaCN=@MaCN AND GioVao>@Tu AND GioVao<@Den UNION SELECT GioRa FROM dbo.LUOT_CHECK_IN
 WHERE MaCN=@MaCN AND GioRa>@Tu AND GioRa<@Den
), doan AS (SELECT ts,LEAD(ts) OVER(ORDER BY ts) AS den FROM moc),
tai AS (SELECT d.*,n.SoNguoi FROM doan d CROSS APPLY (
 SELECT COUNT_BIG(DISTINCT i.MaHV) AS SoNguoi FROM dbo.LUOT_CHECK_IN i WHERE i.MaCN=@MaCN AND i.GioVao<=d.ts
 AND (i.GioRa IS NULL OR i.GioRa>d.ts)) n WHERE d.den>d.ts)
SELECT cn.MaCN,cn.SucChua,(SELECT COUNT_BIG(*) FROM dbo.LUOT_CHECK_IN WHERE MaCN=@MaCN AND GioVao>=@Tu AND GioVao<@Den) AS SoLuotVao,
 CASE WHEN q.SoLuotMoCanXacMinh=0 THEN (SELECT SoNguoi FROM tai WHERE ts=@Tu) END AS CoMatLucDau,
 CASE WHEN q.SoLuotMoCanXacMinh=0 THEN (SELECT SoNguoi*1.0/cn.SucChua FROM tai WHERE ts=@Tu) END AS TyLeLucDau,
 q.SoLuotMoCanXacMinh,CASE WHEN q.SoLuotMoCanXacMinh=0 THEN (SELECT SUM(CONVERT(float,SoNguoi)*DATEDIFF_BIG(second,ts,den)) FROM tai)
 /NULLIF(DATEDIFF_BIG(second,@Tu,@Den),0)/cn.SucChua END AS TyLeTrungBinh
 FROM dbo.CHI_NHANH cn CROSS JOIN chatLuong q CROSS JOIN hienTai h WHERE @Den<=h.luc AND cn.MaCN=@MaCN AND @Den>@Tu;';

-- usp_KiemKeTon
EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE dbo.usp_KiemKeTon
 @MaCN bigint, @MaSP bigint, @TonThucTe int AS
BEGIN
 SET NOCOUNT ON;
 UPDATE dbo.TON_KHO
 SET SoLuongTon = @TonThucTe, CapNhatLuc = SYSDATETIMEOFFSET()
 WHERE MaCN = @MaCN AND MaSP = @MaSP;
 IF @@ROWCOUNT = 0 THROW 51040, N''QT-06: Không tìm thấy dòng tồn kho cần kiểm kê.'', 1;
END;';

-- TR_RB_ChinhSachSP
EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER dbo.TR_RB_ChinhSachSP ON dbo.SP_CHINH_SACH_HOA_HONG AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON; SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
 IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.SP_CHINH_SACH_HOA_HONG p ON p.MaCN=i.MaCN AND p.MaSP=i.MaSP
  AND p.HieuLucTu<>i.HieuLucTu AND (i.HieuLucDen IS NULL OR p.HieuLucTu<=i.HieuLucDen)
  AND (p.HieuLucDen IS NULL OR i.HieuLucTu<=p.HieuLucDen))
 THROW 51075,N''QT-06: Chính sách hoa hồng sản phẩm tại chi nhánh bị chồng lấn.'',1;
END;';

-- v_RB_CanCuHoaHongBanHang
EXEC sys.sp_executesql N'CREATE OR ALTER VIEW dbo.v_RB_CanCuHoaHongBanHang AS
SELECT h.MaNVLap,h.MaCN,h.ThanhToanLuc,c.MaHD,c.SoDong,c.MaSP,c.SoLuong*c.DonGia-c.GiamGiaPB AS TienSauGiam,
 p.MucHoaHong,CASE WHEN p.MaSP IS NULL THEN N''Cần xác minh chính sách'' ELSE N''Đã có chính sách'' END AS DoiSoat
FROM dbo.HOA_DON h JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD=h.MaHD
LEFT JOIN dbo.SP_CHINH_SACH_HOA_HONG p ON p.MaCN=h.MaCN AND p.MaSP=c.MaSP AND p.HieuLucTu<=CONVERT(date,SWITCHOFFSET(h.ThanhToanLuc,''+07:00''))
 AND (p.HieuLucDen IS NULL OR p.HieuLucDen>=CONVERT(date,SWITCHOFFSET(h.ThanhToanLuc,''+07:00'')))
WHERE h.TrangThaiHD=N''DA_THANH_TOAN'' AND c.MaSP IS NOT NULL;';

-- v_RB_DanhGiaHLV
EXEC sys.sp_executesql N'CREATE OR ALTER VIEW dbo.v_RB_DanhGiaHLV AS
-- RB-81
SELECT n.MaNV,n.HoTen,COUNT_BIG(d.SoSao) AS SoDanhGia,AVG(CONVERT(decimal(5,2),d.SoSao)) AS DiemTrungBinh,
 CASE WHEN COUNT_BIG(d.SoSao)=0 THEN N''Chưa có đánh giá'' ELSE N''Đã có đánh giá'' END AS TrangThaiDanhGia
FROM dbo.NHAN_VIEN n LEFT JOIN dbo.LICH_PT p ON p.MaNVHLV=n.MaNV
LEFT JOIN dbo.DANH_GIA_PT d ON d.MaLichPT=p.MaLichPT WHERE n.CoChucNangHLV=1 GROUP BY n.MaNV,n.HoTen;';

-- Kiểm tra dữ liệu có sẵn; không phát lại tác vụ xuất kho hay cấp gói.
IF EXISTS (SELECT 1 FROM dbo.LUOT_CHECK_IN i LEFT JOIN dbo.CHECK_IN_TU_DO f ON f.MaCheckIn=i.MaCheckIn
 LEFT JOIN dbo.CHECK_IN_PT p ON p.MaCheckIn=i.MaCheckIn WHERE
 (f.MaCheckIn IS NULL AND p.MaCheckIn IS NULL) OR (f.MaCheckIn IS NOT NULL AND p.MaCheckIn IS NOT NULL))
 THROW 51022,N'RB-22: Có lượt check-in thiếu hoặc trùng loại chi tiết.',1;
    EXEC dbo.usp_RB_KiemHoaDon;
    EXEC dbo.usp_RB_KiemCapGoi;
    EXEC dbo.usp_RB_KiemDiem;
    EXEC dbo.usp_RB_KiemQuyen;
    EXEC dbo.usp_RB_KiemNhanSu;
    EXEC dbo.usp_RB_KiemHang;
COMMIT;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 THROW;
END CATCH;
