-- Đối chiếu DB baseline SMALL sau kiểm thử và đo: 27 bảng không đổi số dòng.
-- Chạy trên database baseline, KHÔNG chạy trên database concurrency giữ fixture.
SET NOCOUNT ON;
EXEC dbo.usp_RB_KiemHoaDon;
EXEC dbo.usp_RB_KiemCapGoi;
EXEC dbo.usp_RB_KiemDiem;
EXEC dbo.usp_RB_KiemQuyen;
EXEC dbo.usp_RB_KiemNhanSu;
EXEC dbo.usp_RB_KiemHang;
DECLARE @expected TABLE(TenBang sysname PRIMARY KEY,SoDong bigint);
INSERT @expected VALUES
('CHI_NHANH',12),('SAN_PHAM',12),('KINH_DOANH_SAN_PHAM',144),
('SP_CHINH_SACH_HOA_HONG',144),('TON_KHO',144),('DICH_VU',5),
('CHI_NHANH_DICH_VU',60),('GOI_DICH_VU',6),('HANG_HOI_VIEN',3),
('HOI_VIEN',120),('LICH_SU_HANG',160),('NHAN_VIEN',84),('HOA_DON',240),
('GIAO_DICH_THANH_TOAN',259),('CHI_TIET_HOA_DON',304),('GOI_DA_MUA',184),
('SU_DUNG_DICH_VU',24),('LICH_PT',120),('LUOT_CHECK_IN',840),
('CHECK_IN_TU_DO',740),('CHECK_IN_PT',100),('NHAT_KY_SUA_CHECK_IN',10),
('DANH_GIA_PT',40),('GIAO_DICH_DIEM',222),('NV_CHINH_SACH_HOA_HONG',12),
('LICH_SU_LUONG',84),('LICH_SU_CONG_TAC',84);
DECLARE @t sysname,@want bigint,@actual bigint,@sql nvarchar(max);
DECLARE counts CURSOR LOCAL FAST_FORWARD FOR SELECT TenBang,SoDong FROM @expected ORDER BY TenBang;
OPEN counts; FETCH NEXT FROM counts INTO @t,@want;
WHILE @@FETCH_STATUS=0
BEGIN
 SET @sql=N'SELECT @n=COUNT_BIG(*) FROM dbo.'+QUOTENAME(@t);
 EXEC sys.sp_executesql @sql,N'@n bigint OUTPUT',@n=@actual OUTPUT;
 IF @actual<>@want THROW 51999,N'Số dòng baseline đã thay đổi.',1;
 FETCH NEXT FROM counts INTO @t,@want;
END;
CLOSE counts; DEALLOCATE counts;
IF @@TRANCOUNT<>0 THROW 51999,N'Còn transaction chưa đóng.',1;
SELECT N'PASS: 27 bảng đúng số dòng SMALL; 6 thủ tục kiểm tra RB đều đạt; không còn transaction mở.' AS KetQua;
SELECT CONVERT(nvarchar(4000),@@VERSION) AS ServerVersion,DB_NAME() AS DatabaseName,
 compatibility_level,collation_name FROM sys.databases WHERE database_id=DB_ID();
GO
