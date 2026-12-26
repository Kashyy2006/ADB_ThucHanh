/* FitLife Hub - TV2 - Nhiệm vụ 4. SQL Server 2016 SP1+ (compatibility >=130).
   Thứ tự: 01_schema.sql -> "02_constraints .sql" -> 03_seed.sql -> file này.
   Không thay thế thủ tục/trigger TV1. App gọi các entry point usp_TV2_*.
   Mã bigint do app cấp, giữ nguyên khi retry; không dùng MAX+1 tại app.
   Mỗi thủ tục ghi BEGIN/COMMIT, lỗi ROLLBACK TOÀN BỘ transaction và THROW,
   giống contract của các thủ tục TV1. Không ghép với transaction không liên quan.
   Khoá ứng dụng dùng chung tuần tự hoá writer demo vì trigger hiện tại kiểm tra
   toàn bảng. Direct DML/TV1 không tham gia cổng khoá này; trigger vẫn bảo vệ RB.
   Chỉ retry toàn bộ khi 1205/51400; tối đa 3 lần, backoff có jitter.
*/
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT ON;
GO
IF OBJECT_ID(N'dbo.usp_XacNhanThanhToan',N'P') IS NULL
 THROW 51401,N'Cần cài 01_schema và 02_constraints trước.',1;
GO
CREATE OR ALTER PROCEDURE dbo.usp_TV2_KhoaGhi AS
BEGIN
 SET NOCOUNT ON;
 IF @@TRANCOUNT=0 THROW 51400,N'Khoá ghi phải nằm trong transaction.',1;
 DECLARE @r int;
 EXEC @r=sys.sp_getapplock @Resource=N'FitLife_TV2_Write',@LockMode='Exclusive',
   @LockOwner='Transaction',@LockTimeout=10000;
 IF @r<0 THROW 51400,N'Không lấy được khoá ghi; hãy thử lại toàn giao tác.',1;
END;
GO
CREATE OR ALTER FUNCTION dbo.fn_TV2_QuyenGoi(@MaHV bigint,@Luc datetimeoffset(0))
RETURNS TABLE AS RETURN
 SELECT g.MaGoiMua,g.MaGoi,g.MaDV,g.NhomSuDung,g.BatDauHL,g.HetHL,g.SoLuotMua,
        l.SoBuoiPT,l.SoLuotDaTru,
        CASE WHEN g.SoLuotMua IS NULL THEN NULL
             ELSE g.SoLuotMua-l.SoBuoiPT-l.SoLuotDaTru END AS SoLuotCon
 FROM dbo.v_RB_Goi g JOIN dbo.v_RB_LuotGoi l ON l.MaGoiMua=g.MaGoiMua
 WHERE g.MaHV=@MaHV AND g.TrangThaiHD=N'DA_THANH_TOAN'
   AND @Luc>=g.ThanhToanLuc
   AND CONVERT(date,SWITCHOFFSET(@Luc,'+07:00'))>=g.BatDauHL
   AND (g.HetHL IS NULL OR CONVERT(date,SWITCHOFFSET(@Luc,'+07:00'))<g.HetHL);
GO
-- T01. Hai result set: hồ sơ; các gói còn hiệu lực (có thể đã hết lượt).
CREATE OR ALTER PROCEDURE dbo.usp_TV2_TraCuuHoiVien
 @CCCD varchar(12),@Luc datetimeoffset(0)
AS
BEGIN
 SET NOCOUNT ON;
 IF @CCCD IS NULL OR @Luc IS NULL THROW 51402,N'Thiếu CCCD hoặc mốc tra cứu.',1;
 SELECT MaHV,CCCD,HoTen,SoDT,Email,NgaySinh,NgayDangKy
 FROM dbo.HOI_VIEN WHERE CCCD=@CCCD;
 SELECT q.* FROM dbo.HOI_VIEN h CROSS APPLY dbo.fn_TV2_QuyenGoi(h.MaHV,@Luc) q
 WHERE h.CCCD=@CCCD ORDER BY q.MaGoiMua;
END;
GO
-- T02. Trigger TR_RB_DangKy mở hạng Silver, thủ tục không chèn lại lịch sử hạng.
CREATE OR ALTER PROCEDURE dbo.usp_TV2_DangKyHoiVien
 @MaHV bigint,@CCCD varchar(12),@HoTen nvarchar(255),@SoDT varchar(25),
 @NgaySinh date,@NgayDangKy date,@Email nvarchar(255)=NULL,@GioiTinh nvarchar(255)=NULL
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON; SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
 BEGIN TRY
  BEGIN TRAN; EXEC dbo.usp_TV2_KhoaGhi;
  IF @MaHV IS NULL OR @MaHV<=0 OR @CCCD IS NULL OR LEN(@CCCD)<>12
    OR @CCCD LIKE '%[^0-9]%' OR NULLIF(LTRIM(RTRIM(@HoTen)),N'') IS NULL
    OR NULLIF(LTRIM(RTRIM(@SoDT)),'') IS NULL OR @NgaySinh IS NULL
    OR @NgayDangKy IS NULL OR @NgaySinh>@NgayDangKy
    THROW 51402,N'Hồ sơ không hợp lệ; CCCD phải có 12 chữ số.',1;
  IF EXISTS(SELECT 1 FROM dbo.HOI_VIEN WHERE MaHV=@MaHV)
  BEGIN
   IF NOT EXISTS(SELECT @MaHV,@CCCD,@HoTen,@SoDT,@Email,@NgaySinh,@GioiTinh,@NgayDangKy
    INTERSECT SELECT MaHV,CCCD,HoTen,SoDT,Email,NgaySinh,GioiTinh,NgayDangKy
    FROM dbo.HOI_VIEN WHERE MaHV=@MaHV)
    THROW 51403,N'Mã hội viên đã dùng cho hồ sơ khác.',1;
  END
  ELSE BEGIN
   IF EXISTS(SELECT 1 FROM dbo.HOI_VIEN WITH(UPDLOCK,HOLDLOCK) WHERE CCCD=@CCCD)
    THROW 51403,N'CCCD đã được đăng ký.',1;
   INSERT dbo.HOI_VIEN(MaHV,CCCD,HoTen,SoDT,Email,NgaySinh,GioiTinh,NgayDangKy)
   VALUES(@MaHV,@CCCD,@HoTen,@SoDT,@Email,@NgaySinh,@GioiTinh,@NgayDangKy);
  END;
  COMMIT;
  SELECT @MaHV AS MaHV,N'OK' AS KetQua;
 END TRY BEGIN CATCH IF XACT_STATE()<>0 ROLLBACK; THROW; END CATCH;
END;
GO
-- T03. JSON: [{"SoDong":1,"MaGoi":1,"MaSP":null,"SoLuong":1,
--             "NgayBatDauYeuCau":"2025-12-16"}]. Giá do DB lấy, không nhận giá từ app.
CREATE OR ALTER PROCEDURE dbo.usp_TV2_LapHoaDon
 @MaHD bigint,@MaHV bigint,@MaCN bigint,@MaNVLap bigint,@NgayLap datetimeoffset(0),
 @DongHang nvarchar(max),@GiamGia numeric(16,2)=0
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON; SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
 BEGIN TRY
  BEGIN TRAN; EXEC dbo.usp_TV2_KhoaGhi;
  IF @MaHD IS NULL OR @MaHD<=0 OR @NgayLap IS NULL OR ISJSON(@DongHang)<>1
    OR @DongHang IS NULL OR LEFT(LTRIM(@DongHang),1)<>'[' OR @GiamGia IS NULL OR @GiamGia<0
    THROW 51404,N'Đầu vào hóa đơn không hợp lệ.',1;
  DECLARE @d TABLE(SoDong int PRIMARY KEY,MaGoi bigint,MaSP bigint,SoLuong int,
   NgayBatDauYeuCau date,DonGia numeric(16,2));
  INSERT @d(SoDong,MaGoi,MaSP,SoLuong,NgayBatDauYeuCau)
  SELECT SoDong,MaGoi,MaSP,SoLuong,NgayBatDauYeuCau FROM OPENJSON(@DongHang)
   WITH(SoDong int,MaGoi bigint,MaSP bigint,SoLuong int,NgayBatDauYeuCau date);
  IF NOT EXISTS(SELECT 1 FROM @d) OR EXISTS(SELECT 1 FROM @d WHERE SoDong IS NULL
    OR SoDong<=0 OR SoLuong IS NULL OR SoLuong<=0 OR (MaGoi IS NULL AND MaSP IS NULL)
    OR (MaGoi IS NOT NULL AND MaSP IS NOT NULL) OR (MaSP IS NOT NULL AND NgayBatDauYeuCau IS NOT NULL))
    THROW 51404,N'Mỗi dòng chọn đúng một gói hoặc sản phẩm, số lượng phải dương.',1;
  -- Retry nhận lại hóa đơn nếu toàn bộ payload khớp, kể cả đã thanh toán.
  IF EXISTS(SELECT 1 FROM dbo.HOA_DON WHERE MaHD=@MaHD)
  BEGIN
   IF NOT EXISTS(SELECT @MaHV,@MaCN,@MaNVLap,@NgayLap,@GiamGia INTERSECT
      SELECT MaHV,MaCN,MaNVLap,NgayLap,GiamGia FROM dbo.HOA_DON WHERE MaHD=@MaHD)
    OR EXISTS(SELECT SoDong,MaGoi,MaSP,SoLuong,NgayBatDauYeuCau FROM @d EXCEPT
      SELECT SoDong,MaGoi,MaSP,SoLuong,NgayBatDauYeuCau FROM dbo.CHI_TIET_HOA_DON WHERE MaHD=@MaHD)
    OR EXISTS(SELECT SoDong,MaGoi,MaSP,SoLuong,NgayBatDauYeuCau FROM dbo.CHI_TIET_HOA_DON WHERE MaHD=@MaHD EXCEPT
      SELECT SoDong,MaGoi,MaSP,SoLuong,NgayBatDauYeuCau FROM @d)
    THROW 51405,N'Mã hóa đơn đã dùng cho yêu cầu khác.',1;
  END
  ELSE BEGIN
   UPDATE d SET DonGia=CASE WHEN d.MaGoi IS NOT NULL THEN g.Gia ELSE k.Gia END
   FROM @d d LEFT JOIN dbo.GOI_DICH_VU g ON g.MaGoi=d.MaGoi
   LEFT JOIN dbo.CHI_NHANH_DICH_VU v ON v.MaCN=@MaCN AND v.MaDV=g.MaDV
   LEFT JOIN dbo.KINH_DOANH_SAN_PHAM k ON k.MaCN=@MaCN AND k.MaSP=d.MaSP
   WHERE (d.MaGoi IS NOT NULL AND v.TrangThaiCungCap=N'DANG_CUNG_CAP')
      OR (d.MaSP IS NOT NULL AND k.TrangThaiSP=N'DANG_KINH_DOANH');
   IF EXISTS(SELECT 1 FROM @d WHERE DonGia IS NULL)
    THROW 51404,N'Mặt hàng không được bán tại chi nhánh.',1;
   IF @GiamGia>=(SELECT SUM(CONVERT(decimal(35,2),SoLuong)*DonGia) FROM @d)
    THROW 51404,N'Schema hiện tại chỉ hỗ trợ hóa đơn có thực trả dương.',1;
   INSERT dbo.HOA_DON(MaHD,MaHV,MaCN,MaNVLap,NgayLap,TrangThaiHD,GiamGia)
   VALUES(@MaHD,@MaHV,@MaCN,@MaNVLap,@NgayLap,N'CHO_THANH_TOAN',@GiamGia);
   INSERT dbo.CHI_TIET_HOA_DON(MaHD,SoDong,MaGoi,MaSP,SoLuong,DonGia,NgayBatDauYeuCau)
   SELECT @MaHD,SoDong,MaGoi,MaSP,SoLuong,DonGia,NgayBatDauYeuCau FROM @d;
  END;
  COMMIT;
  SELECT * FROM dbo.v_RB_TienHoaDon WHERE MaHD=@MaHD;
 END TRY BEGIN CATCH IF XACT_STATE()<>0 ROLLBACK; THROW; END CATCH;
END;
GO
-- T04. Chỉ gọi sau khi app đã xác minh tiền mặt / chữ ký callback cổng thanh toán.
CREATE OR ALTER PROCEDURE dbo.usp_TV2_XacNhanThanhToan
 @MaHD bigint,@MaGD bigint,@HinhThuc nvarchar(60),@SoTien numeric(16,2),
 @ThanhToanLuc datetimeoffset(0),@MaThamChieu nvarchar(255)=NULL
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON; SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
 BEGIN TRY
  BEGIN TRAN; EXEC dbo.usp_TV2_KhoaGhi;
  IF @MaGD IS NULL OR @MaGD<=0 OR @SoTien IS NULL OR @SoTien<=0 OR @ThanhToanLuc IS NULL
    OR @HinhThuc IS NULL OR @HinhThuc NOT IN(N'TIEN_MAT',N'VNPAY',N'THE')
    OR (@HinhThuc<>N'TIEN_MAT' AND NULLIF(LTRIM(RTRIM(@MaThamChieu)),N'') IS NULL)
    THROW 51406,N'Thông tin xác nhận thu không hợp lệ.',1;
  IF EXISTS(SELECT 1 FROM dbo.HOA_DON WHERE MaHD=@MaHD AND TrangThaiHD=N'DA_THANH_TOAN'
    AND ThanhToanLuc<>@ThanhToanLuc) THROW 51406,N'Retry phải giữ nguyên thời điểm xác nhận.',1;
  EXEC dbo.usp_XacNhanThanhToan @MaHD,@MaGD,@HinhThuc,@SoTien,@ThanhToanLuc,@MaThamChieu;
  COMMIT;
  SELECT * FROM dbo.v_RB_TienHoaDon WHERE MaHD=@MaHD;
 END TRY BEGIN CATCH IF XACT_STATE()<>0 ROLLBACK; THROW; END CATCH;
END;
GO
-- T05. AS-02: đặt giữ một buổi; hoàn thành vẫn đếm chính lịch, không ghi SU_DUNG_DICH_VU.
CREATE OR ALTER PROCEDURE dbo.usp_TV2_DatLichPT
 @MaLichPT bigint,@MaHV bigint,@MaGoiMua bigint,@MaNVHLV bigint,@MaCN bigint,
 @BatDau datetimeoffset(0),@KetThuc datetimeoffset(0)
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON; SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
 BEGIN TRY
  BEGIN TRAN; EXEC dbo.usp_TV2_KhoaGhi;
  IF @MaLichPT IS NULL OR @MaLichPT<=0 OR @BatDau IS NULL OR @KetThuc IS NULL OR @KetThuc<=@BatDau
   THROW 51407,N'Khung giờ lịch PT không hợp lệ.',1;
  IF EXISTS(SELECT 1 FROM dbo.LICH_PT WHERE MaLichPT=@MaLichPT)
  BEGIN
   IF NOT EXISTS(SELECT @MaGoiMua,@MaNVHLV,@MaCN,@BatDau,@KetThuc INTERSECT
     SELECT MaGoiMua,MaNVHLV,MaCNDienRa,BatDau,KetThuc FROM dbo.LICH_PT WHERE MaLichPT=@MaLichPT)
     OR NOT EXISTS(SELECT 1 FROM dbo.v_RB_Goi WHERE MaGoiMua=@MaGoiMua AND MaHV=@MaHV)
     THROW 51407,N'Mã lịch đã dùng cho yêu cầu khác.',1;
  END
  ELSE BEGIN
   IF NOT EXISTS(SELECT 1 FROM dbo.fn_TV2_QuyenGoi(@MaHV,@BatDau)
      WHERE MaGoiMua=@MaGoiMua AND NhomSuDung='PT' AND SoLuotCon>0)
    THROW 51408,N'Gói PT không thuộc hội viên, ngoài hạn hoặc hết buổi.',1;
   IF EXISTS(SELECT 1 FROM dbo.LICH_PT p JOIN dbo.v_RB_Goi g ON g.MaGoiMua=p.MaGoiMua
     WHERE p.TrangThaiPT<>N'DA_HUY' AND p.BatDau<@KetThuc AND @BatDau<p.KetThuc
       AND (p.MaNVHLV=@MaNVHLV OR g.MaHV=@MaHV))
    THROW 51409,N'Trùng giờ HLV hoặc hội viên.',1;
   INSERT dbo.LICH_PT(MaLichPT,MaGoiMua,MaNVHLV,MaCNDienRa,BatDau,KetThuc,TrangThaiPT)
   VALUES(@MaLichPT,@MaGoiMua,@MaNVHLV,@MaCN,@BatDau,@KetThuc,N'DA_DAT');
  END;
  COMMIT;
  SELECT * FROM dbo.LICH_PT WHERE MaLichPT=@MaLichPT;
 END TRY BEGIN CATCH IF XACT_STATE()<>0 ROLLBACK; THROW; END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_TV2_ChuyenTrangThaiPT
 @MaLichPT bigint,@MaHV bigint,@TrangThai nvarchar(255)
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON; SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
 BEGIN TRY
  BEGIN TRAN; EXEC dbo.usp_TV2_KhoaGhi;
  IF @TrangThai IS NULL OR @TrangThai NOT IN(N'DA_HUY',N'HOAN_THANH')
   THROW 51410,N'Chỉ nhận DA_HUY hoặc HOAN_THANH.',1;
  DECLARE @cu nvarchar(255);
  SELECT @cu=p.TrangThaiPT FROM dbo.LICH_PT p JOIN dbo.v_RB_Goi g ON g.MaGoiMua=p.MaGoiMua
   WHERE p.MaLichPT=@MaLichPT AND g.MaHV=@MaHV;
  IF @cu IS NULL THROW 51410,N'Không tìm thấy lịch của hội viên.',1;
  IF @cu<>@TrangThai BEGIN
   IF @cu<>N'DA_DAT' THROW 51410,N'Lịch đã kết thúc, không thể đổi trạng thái.',1;
   IF @TrangThai=N'DA_HUY' AND EXISTS(SELECT 1 FROM dbo.CHECK_IN_PT WHERE MaLichPT=@MaLichPT)
    THROW 51410,N'Lịch đã có check-in, cần nhân viên đối soát.',1;
   UPDATE dbo.LICH_PT SET TrangThaiPT=@TrangThai WHERE MaLichPT=@MaLichPT;
  END;
  COMMIT;
  SELECT @MaLichPT AS MaLichPT,@TrangThai AS TrangThaiPT;
 END TRY BEGIN CATCH IF XACT_STATE()<>0 ROLLBACK; THROW; END CATCH;
END;
GO
-- T06. Retry cùng mã phải khớp toàn bộ; không tạo lượt mới khi đã có lượt mở.
CREATE OR ALTER PROCEDURE dbo.usp_TV2_CheckIn
 @MaCheckIn bigint,@MaHV bigint,@MaCN bigint,@GioVao datetimeoffset(0),@ThietBi nvarchar(255),
 @MaGoiMua bigint=NULL,@MaLichPT bigint=NULL
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON; SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
 BEGIN TRY
  BEGIN TRAN; EXEC dbo.usp_TV2_KhoaGhi;
  IF @MaCheckIn IS NULL OR @MaCheckIn<=0 OR @GioVao IS NULL OR NULLIF(LTRIM(RTRIM(@ThietBi)),N'') IS NULL
   OR (@MaGoiMua IS NULL AND @MaLichPT IS NULL) OR (@MaGoiMua IS NOT NULL AND @MaLichPT IS NOT NULL)
    THROW 51411,N'Check-in cần thiết bị, giờ vào và đúng một nguồn quyền.',1;
  IF EXISTS(SELECT 1 FROM dbo.LUOT_CHECK_IN WHERE MaCheckIn=@MaCheckIn)
  BEGIN
   IF NOT EXISTS(SELECT @MaHV,@MaCN,@GioVao,@ThietBi,@MaGoiMua,@MaLichPT INTERSECT
     SELECT i.MaHV,i.MaCN,i.GioVao,i.ThietBi,f.MaGoiMua,p.MaLichPT
     FROM dbo.LUOT_CHECK_IN i LEFT JOIN dbo.CHECK_IN_TU_DO f ON f.MaCheckIn=i.MaCheckIn
     LEFT JOIN dbo.CHECK_IN_PT p ON p.MaCheckIn=i.MaCheckIn WHERE i.MaCheckIn=@MaCheckIn)
    THROW 51411,N'Mã check-in đã dùng cho yêu cầu khác.',1;
  END
  ELSE BEGIN
   IF EXISTS(SELECT 1 FROM dbo.LUOT_CHECK_IN WHERE MaHV=@MaHV AND GioRa IS NULL)
    THROW 51412,N'Hội viên đã có lượt mở; đối soát trước khi vào lại.',1;
   DECLARE @goi bigint=@MaGoiMua;
   IF @MaLichPT IS NOT NULL BEGIN
    SELECT @goi=MaGoiMua FROM dbo.LICH_PT WHERE MaLichPT=@MaLichPT AND TrangThaiPT=N'DA_DAT'
      AND MaCNDienRa=@MaCN AND CONVERT(date,SWITCHOFFSET(BatDau,'+07:00'))=CONVERT(date,SWITCHOFFSET(@GioVao,'+07:00'));
    IF @goi IS NULL OR EXISTS(SELECT 1 FROM dbo.CHECK_IN_PT WHERE MaLichPT=@MaLichPT)
     THROW 51413,N'Lịch PT không hợp lệ hoặc đã được check-in.',1;
   END;
   IF NOT EXISTS(SELECT 1 FROM dbo.fn_TV2_QuyenGoi(@MaHV,@GioVao) q
     JOIN dbo.CHI_NHANH_DICH_VU d ON d.MaCN=@MaCN AND d.MaDV=q.MaDV AND d.TrangThaiCungCap=N'DANG_CUNG_CAP'
     WHERE q.MaGoiMua=@goi AND ((@MaLichPT IS NOT NULL AND q.NhomSuDung='PT')
       OR (@MaLichPT IS NULL AND q.NhomSuDung='TU_DO' AND (q.SoLuotCon IS NULL OR q.SoLuotCon>0))))
    THROW 51413,N'Quyền vào tập không hợp lệ tại chi nhánh và thời điểm này.',1;
   EXEC dbo.usp_GhiCheckIn @MaCheckIn,@MaHV,@MaCN,@GioVao,@ThietBi,@MaGoiMua,@MaLichPT;
  END;
  COMMIT;
  SELECT * FROM dbo.LUOT_CHECK_IN WHERE MaCheckIn=@MaCheckIn;
 END TRY BEGIN CATCH IF XACT_STATE()<>0 ROLLBACK; THROW; END CATCH;
END;
GO
-- T07. Khoá theo mã lượt, không đóng nhầm lượt mới khi retry một lần ra cũ.
CREATE OR ALTER PROCEDURE dbo.usp_TV2_CheckOut
 @MaCheckIn bigint,@MaHV bigint,@MaCN bigint,@GioRa datetimeoffset(0)
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON; SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
 BEGIN TRY
  BEGIN TRAN; EXEC dbo.usp_TV2_KhoaGhi;
  DECLARE @vao datetimeoffset(0),@ra datetimeoffset(0);
  SELECT @vao=GioVao,@ra=GioRa FROM dbo.LUOT_CHECK_IN WITH(UPDLOCK,HOLDLOCK)
  WHERE MaCheckIn=@MaCheckIn AND MaHV=@MaHV AND MaCN=@MaCN;
  IF @vao IS NULL OR @GioRa IS NULL OR @GioRa<@vao THROW 51414,N'Không có lượt phù hợp hoặc giờ ra trước giờ vào.',1;
  IF @ra IS NOT NULL AND @ra<>@GioRa THROW 51414,N'Lượt đã đóng với giờ ra khác.',1;
  IF @ra IS NULL EXEC dbo.usp_CheckOut @MaHV,@MaCN,@GioRa;
  COMMIT;
  SELECT * FROM dbo.LUOT_CHECK_IN WHERE MaCheckIn=@MaCheckIn;
 END TRY BEGIN CATCH IF XACT_STATE()<>0 ROLLBACK; THROW; END CATCH;
END;
GO
-- T08. Khoảng [Tu,Den), không nhân bản tổng tiền bởi JOIN giao dịch thanh toán.
CREATE OR ALTER PROCEDURE dbo.usp_TV2_DoanhThu
 @MaCN bigint,@Tu datetimeoffset(0),@Den datetimeoffset(0)
AS
BEGIN
 SET NOCOUNT ON;
 IF @MaCN IS NULL OR @Tu IS NULL OR @Den IS NULL OR @Den<=@Tu THROW 51415,N'Bộ lọc doanh thu không hợp lệ.',1;
 SELECT h.MaCN,COUNT_BIG(*) AS SoHoaDon,SUM(t.ThucTra) AS DoanhThuVND
 FROM dbo.HOA_DON h JOIN dbo.v_RB_TienHoaDon t ON t.MaHD=h.MaHD
 WHERE h.MaCN=@MaCN AND h.TrangThaiHD=N'DA_THANH_TOAN' AND h.ThanhToanLuc>=@Tu AND h.ThanhToanLuc<@Den
 GROUP BY h.MaCN;
END;
GO
IF DATABASE_PRINCIPAL_ID(N'FitLife_TV2_Demo') IS NULL CREATE ROLE FitLife_TV2_Demo;
GRANT EXECUTE ON dbo.usp_TV2_TraCuuHoiVien TO FitLife_TV2_Demo;
GRANT EXECUTE ON dbo.usp_TV2_DangKyHoiVien TO FitLife_TV2_Demo;
GRANT EXECUTE ON dbo.usp_TV2_LapHoaDon TO FitLife_TV2_Demo;
GRANT EXECUTE ON dbo.usp_TV2_XacNhanThanhToan TO FitLife_TV2_Demo;
GRANT EXECUTE ON dbo.usp_TV2_DatLichPT TO FitLife_TV2_Demo;
GRANT EXECUTE ON dbo.usp_TV2_ChuyenTrangThaiPT TO FitLife_TV2_Demo;
GRANT EXECUTE ON dbo.usp_TV2_CheckIn TO FitLife_TV2_Demo;
GRANT EXECUTE ON dbo.usp_TV2_CheckOut TO FitLife_TV2_Demo;
GRANT EXECUTE ON dbo.usp_TV2_DoanhThu TO FitLife_TV2_Demo;
-- Không GRANT DML trực tiếp. Ownership chain dbo cho phép gọi thủ tục TV1 nội bộ.
-- App tự xác thực người dùng, quyền chi nhánh và chủ hồ sơ; role này dành cho backend tin cậy.
GO
