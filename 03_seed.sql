/*
FitLife Hub | TV1 | SQL Server 2016 SP1+ | chạy trong SSMS
HƯỚNG DẪN NẠP DỮ LIỆU TRONG SSMS
1. Kết nối SQL Server. Trong Object Explorer chọn Databases > New Database,
   ví dụ FitLife_SMALL. Chọn database này trong danh sách database của từng cửa sổ truy vấn.
2. Mở 01_schema.sql và nhấn F5 để tạo 27 bảng. Khi chạy thành công, mở
   02_constraints .sql (tên file có khoảng trắng trước .sql), chọn cùng database và nhấn F5.
   Bật đầy đủ trigger và ràng buộc; có thể sao lưu database trống sau bước này.
3. Mở file này, chọn cùng database. Đặt @QuyMo = 'SMALL', 'MEDIUM' hoặc 'LARGE';
   giữ @Seed = 20602 cho lần so sánh chuẩn. Nhấn F5 để chạy toàn bộ file bằng
   tài khoản có quyền nạp các bảng dbo (ví dụ db_owner của database thử nghiệm).
4. Sau COMMIT, bảng Results đầu tiên có 27 dòng: SoDongDuKien, SoDong thực đếm
   bằng COUNT_BIG(*), ChenhLech và SHA256 cho từng bảng. ChenhLech phải bằng 0.
   Bảng thứ hai thống kê theo chi nhánh. Trong SSMS, dùng Save Results As để lưu số thực đo.
5. Để đo mức khác hoặc lặp lại, tạo database thử nghiệm mới và chạy lại bước 2–4,
   hoặc khôi phục bản sao trống sau bước 2 rồi chạy bước 3–4. Cùng phiên bản 01/02,
   quy mô, seed và collation phải cho cùng SHA256 theo từng bảng khi @TinhHash = 1.
   Nếu gặp lỗi khi nạp, xem thông báo trong Messages; giao dịch nạp được rollback.
Dữ liệu mô phỏng năm 2025, múi giờ Việt Nam. Mốc báo cáo là 15/12/2025 20:00.
Hóa đơn gia nhập và hóa đơn sản phẩm tách riêng. Đợt thu gia nhập cố định lúc
07:00 (+07:00), trùng 00:00 UTC để trigger xét hạng tương thích cột HieuLucTu kiểu date.
Lượt đến dồn vào sáng và chiều tối. Bốn chi nhánh đông chiếm 2/3 số hội viên.
Các tỷ lệ dưới đây dùng cho benchmark, không phải số quan sát của hệ thống thật.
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

DECLARE @QuyMo varchar(10) = 'SMALL';     -- SMALL: 120, MEDIUM: 600, LARGE: 2400 hội viên
DECLARE @Seed int = 20602;
DECLARE @TinhHash bit = 1;               -- 0 để bỏ qua bước tạo dấu đối chiếu cuối file
DECLARE @N int = CASE @QuyMo WHEN 'SMALL' THEN 120 WHEN 'MEDIUM' THEN 600 WHEN 'LARGE' THEN 2400 END;
DECLARE @Goc datetimeoffset(0) = '2025-01-01T00:00:00+07:00';
DECLARE @Chot datetimeoffset(0) = '2025-12-15T20:00:00+07:00';
DECLARE @TonDau int = @N*4;
IF @N IS NULL THROW 51300,N'Quy mô hợp lệ: SMALL, MEDIUM, LARGE.',1;
IF OBJECT_ID(N'dbo.TR_RB_HOA_DON',N'TR') IS NULL OR OBJECT_ID(N'dbo.TR_RB_DangKy',N'TR') IS NULL
    THROW 51301,N'Hãy cài đủ schema và constraints trước khi seed.',1;

BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @Khoa int;
 EXEC @Khoa=sys.sp_getapplock @Resource=N'FitLifeHub_03_seed',@LockMode='Exclusive',
     @LockOwner='Transaction',@LockTimeout=0;
 IF @Khoa<0 THROW 51302,N'Đang có phiên khác sinh dữ liệu.',1;
 -- Sáu bảng gốc độc lập. Các bảng còn lại đều phụ thuộc ít nhất một bảng gốc qua FK.
 IF EXISTS (SELECT 1 FROM dbo.CHI_NHANH) OR EXISTS (SELECT 1 FROM dbo.DICH_VU)
 OR EXISTS (SELECT 1 FROM dbo.SAN_PHAM) OR EXISTS (SELECT 1 FROM dbo.NHAN_VIEN)
 OR EXISTS (SELECT 1 FROM dbo.HOI_VIEN) OR EXISTS (SELECT 1 FROM dbo.HANG_HOI_VIEN)
    THROW 51303,N'Database đã có dữ liệu. Hãy chọn database thử nghiệm trống sau bước 02.',1;

 CREATE TABLE #So(n int PRIMARY KEY);
 ;WITH chuSo(d) AS (SELECT d FROM (VALUES(0),(1),(2),(3),(4),(5),(6),(7),(8),(9)) v(d))
 INSERT #So(n) SELECT x.n FROM chuSo a CROSS JOIN chuSo b CROSS JOIN chuSo c CROSS JOIN chuSo d
 CROSS APPLY (SELECT 1+a.d+10*b.d+100*c.d+1000*d.d) x(n) WHERE x.n<=@N;

 INSERT dbo.HANG_HOI_VIEN(MaHang,TenHang,NguongChiTieu12Th)
 VALUES (1,N'SILVER',0),(2,N'GOLD',2000000),(3,N'PLATINUM',4000000);
 INSERT dbo.DICH_VU(MaDV,TenDV,MoTa,NhomSuDung)
 VALUES (1,N'Gym',N'Tập tự do','TU_DO'),(2,N'Yoga',N'Tập yoga','TU_DO'),
 (3,N'GroupX',N'Lớp nhóm','TU_DO'),(4,N'PT',N'Huấn luyện cá nhân','PT'),
 (5,N'Spa',N'Chăm sóc theo lượt','THEO_LUOT');
 INSERT dbo.GOI_DICH_VU(MaGoi,MaDV,TenGoi,LoaiGoi,ThoiHan,SoLuotQD,Gia)
 VALUES (1,1,N'Gym năm',N'THOI_HAN',365,NULL,450000),
 (2,2,N'Yoga năm',N'THOI_HAN',365,NULL,520000),
 (3,3,N'GroupX năm',N'THOI_HAN',365,NULL,600000),
 (4,4,N'PT cơ bản',N'GIOI_HAN_BUOI',365,6,2400000),
 (5,5,N'Vé Spa lẻ',N'VE_SPA_LE',90,1,150000),
 (6,4,N'PT chuyên sâu',N'GIOI_HAN_BUOI',365,12,4200000);

 INSERT dbo.CHI_NHANH(MaCN,TenCN,DiaChi,SoDT,GioHoatDong,SucChua)
 SELECT n,CONCAT(N'FitLife ',v.Ten),CONCAT(10+n,N' Đường số ',n,N', ',v.Ten),
 CONCAT('0287000',RIGHT('0000'+CONVERT(varchar(4),n),4)),N'06:00-22:00',CASE WHEN n<=4 THEN 180 ELSE 90 END
 FROM (VALUES(1,N'Quận 1'),(2,N'Quận 3'),(3,N'Bình Thạnh'),(4,N'Thủ Đức'),
 (5,N'Gò Vấp'),(6,N'Phú Nhuận'),(7,N'Tân Bình'),(8,N'Quận 7'),
 (9,N'Quận 10'),(10,N'Bình Tân'),(11,N'Tân Phú'),(12,N'Quận 8')) v(n,Ten);
 INSERT dbo.CHI_NHANH_DICH_VU(MaCN,MaDV,TrangThaiCungCap)
 SELECT b.MaCN,d.MaDV,N'DANG_CUNG_CAP' FROM dbo.CHI_NHANH b CROSS JOIN dbo.DICH_VU d;

 INSERT dbo.SAN_PHAM(MaSP,TenSP,LoaiSP)
 SELECT n,CONCAT(CASE WHEN n<=6 THEN N'Nước thể thao ' ELSE N'Phụ kiện tập ' END,n),
 CASE WHEN n<=6 THEN N'DINH_DUONG' ELSE N'PHU_KIEN' END FROM #So WHERE n<=12;
 INSERT dbo.KINH_DOANH_SAN_PHAM(MaCN,MaSP,Gia,TrangThaiSP)
 SELECT b.MaCN,p.MaSP,18000+p.MaSP*5000+b.MaCN*100,N'DANG_KINH_DOANH'
 FROM dbo.CHI_NHANH b CROSS JOIN dbo.SAN_PHAM p;
 INSERT dbo.TON_KHO(MaCN,MaSP,SoLuongTon,CapNhatLuc)
 SELECT MaCN,MaSP,@TonDau,@Goc FROM dbo.KINH_DOANH_SAN_PHAM;
 INSERT dbo.SP_CHINH_SACH_HOA_HONG(MaCN,MaSP,HieuLucTu,HieuLucDen,MucHoaHong)
 SELECT MaCN,MaSP,'20240101',NULL,3+MaSP%5 FROM dbo.KINH_DOANH_SAN_PHAM;
 INSERT dbo.NV_CHINH_SACH_HOA_HONG(MaCN,HieuLucTu,HieuLucDen,MucTienMoiBuoi)
 SELECT MaCN,'20240101',NULL,85000+MaCN*1000 FROM dbo.CHI_NHANH;

 -- Mỗi chi nhánh có một lễ tân (đuôi 00) và sáu HLV (01..06).
 INSERT dbo.NHAN_VIEN(MaNV,HoTen,SoDT,ChucVu,CoChucNangHLV,NgayVaoLam)
 SELECT b.MaCN*100+v.k,CONCAT(v.Ten,N' ',b.MaCN,N'-',v.k),
 CONCAT('090',RIGHT('0000000'+CONVERT(varchar(7),b.MaCN*100+v.k),7)),
 CASE WHEN v.k=0 THEN N'Lễ tân' ELSE N'HLV' END,CASE WHEN v.k=0 THEN 0 ELSE 1 END,'20240101'
 FROM dbo.CHI_NHANH b CROSS JOIN (VALUES(0,N'Phạm An'),(1,N'Lê Minh'),(2,N'Võ Hà'),
 (3,N'Đỗ Nam'),(4,N'Ngô Vy'),(5,N'Vũ Sơn'),(6,N'Lý Anh')) v(k,Ten);
 INSERT dbo.LICH_SU_CONG_TAC(MaNV,BatDau,MaCN,KetThuc)
 SELECT MaNV,'20240101',MaNV/100,NULL FROM dbo.NHAN_VIEN;
 INSERT dbo.LICH_SU_LUONG(MaNV,HieuLucTu,HieuLucDen,LuongCoBan)
 SELECT MaNV,'20240101',NULL,8000000+(MaNV%100)*500000 FROM dbo.NHAN_VIEN;

 -- Hàm băm chỉ phụ thuộc seed và số thứ tự. Không dùng RAND(), NEWID() hoặc giờ máy.
 SELECT n AS MaHV,CASE WHEN x.o<16 THEN 1+x.o%4 ELSE 5+x.o-16 END AS MaCN,
 h.r,DATEADD(day,h.r%288,@Goc) AS NgayMua
 INTO #HoiVien FROM #So
 CROSS APPLY (SELECT CONVERT(int,SUBSTRING(HASHBYTES('SHA2_256',CONCAT(@Seed,':',n)),1,4)) & 2147483647 AS r) h
 CROSS APPLY (SELECT CONVERT(int,(CONVERT(bigint,n)-1+5*((n-1)/24)+(CONVERT(bigint,@Seed)%24+24)%24)%24) AS o) x;
 CREATE UNIQUE CLUSTERED INDEX IX_HV ON #HoiVien(MaHV);
 INSERT dbo.HOI_VIEN(MaHV,CCCD,HoTen,SoDT,Email,NgaySinh,GioiTinh,NgayDangKy)
 SELECT MaHV,RIGHT('000000000000'+CONVERT(varchar(12),MaHV),12),
 CONCAT(CHOOSE(1+r%5,N'Nguyễn',N'Trần',N'Lê',N'Phạm',N'Võ'),N' ',
 CHOOSE(1+(r/5)%5,N'Minh Anh',N'Gia Bảo',N'Hoàng Nam',N'Thảo Vy',N'Khánh Linh')),
 CONCAT('08',RIGHT('00000000'+CONVERT(varchar(8),MaHV),8)),CONCAT('hv',MaHV,'@example.test'),
 DATEADD(day,r%11000,CONVERT(date,'19750101')),CASE WHEN r%2=0 THEN N'Nữ' ELSE N'Nam' END,
 CONVERT(date,DATEADD(day,-1-r%30,NgayMua)) FROM #HoiVien;

 -- Hóa đơn 2*HV-1 mua quyền sử dụng; 2*HV mua sản phẩm sau 1..20 ngày.
 SELECT hv.MaHV*2-v.Goi AS MaHD,hv.MaHV,hv.MaCN,v.Goi,hv.r,t.Luc,
 CASE WHEN v.Goi=1 OR hv.MaHV%20<17 THEN N'DA_THANH_TOAN'
      WHEN hv.MaHV%20=17 THEN N'CHO_THANH_TOAN' ELSE N'DA_HUY' END AS Dich,
 CASE WHEN hv.MaHV%7=0 THEN 5000 ELSE 0 END AS Giam
 INTO #Don FROM #HoiVien hv CROSS JOIN (VALUES(1),(0)) v(Goi)
 CROSS APPLY (SELECT CASE WHEN v.Goi=1 THEN DATEADD(hour,7,hv.NgayMua)
 ELSE DATEADD(minute,480+hv.r%720,DATEADD(day,1+hv.r%20,hv.NgayMua)) END) t(Luc);
 CREATE UNIQUE CLUSTERED INDEX IX_Don ON #Don(MaHD);
 INSERT dbo.HOA_DON(MaHD,MaHV,MaCN,MaNVLap,NgayLap,TrangThaiHD,GiamGia,ThanhToanLuc)
 SELECT MaHD,MaHV,MaCN,MaCN*100,DATEADD(minute,-3,Luc),N'CHO_THANH_TOAN',Giam,NULL FROM #Don;

 INSERT dbo.CHI_TIET_HOA_DON(MaHD,SoDong,MaGoi,MaSP,SoLuong,DonGia,GiamGiaPB,NgayBatDauYeuCau)
 SELECT d.MaHD,x.Dong,g.MaGoi,NULL,1,g.Gia,0,CONVERT(date,d.Luc)
 FROM #Don d CROSS APPLY (VALUES (1,1+d.r%3),
 (2,CASE WHEN d.MaHV%3=0 THEN CASE WHEN d.MaHV%9=0 THEN 6 ELSE 4 END END),
 (3,CASE WHEN d.MaHV%5=0 THEN 5 END)) x(Dong,MaGoi)
 JOIN dbo.GOI_DICH_VU g ON g.MaGoi=x.MaGoi WHERE d.Goi=1;
 INSERT dbo.CHI_TIET_HOA_DON(MaHD,SoDong,MaGoi,MaSP,SoLuong,DonGia,GiamGiaPB)
 SELECT d.MaHD,1,NULL,k.MaSP,1+d.r%3,k.Gia,0 FROM #Don d
 JOIN dbo.KINH_DOANH_SAN_PHAM k ON k.MaCN=d.MaCN AND k.MaSP=1+(d.r/11)%12 WHERE d.Goi=0;
 UPDATE c SET GiamGiaPB=p.GiamGiaDung FROM dbo.CHI_TIET_HOA_DON c
 JOIN dbo.v_RB_PhanBo p ON p.MaHD=c.MaHD AND p.SoDong=c.SoDong WHERE p.GiamGiaDung<>0;

 -- Tạo một số lần thử thất bại trước khi thu lại thành công. Chốt nhiều hóa đơn
 -- trong cùng lệnh để trigger cấp gói, xuất hàng, sinh điểm và cập nhật lịch sử hạng.
 INSERT dbo.GIAO_DICH_THANH_TOAN(MaGD,MaHD,HinhThuc,TrangThaiGD,SoTien,MaThamChieu)
 SELECT d.MaHD*2,d.MaHD,CHOOSE(1+d.r%3,N'TIEN_MAT',N'VNPAY',N'THE'),
 CASE d.Dich WHEN N'DA_THANH_TOAN' THEN N'THANH_CONG' WHEN N'DA_HUY' THEN N'THAT_BAI' ELSE N'CHO_XU_LY' END,
 h.ThucTra,CONCAT('FIT-',d.MaHD,'-2') FROM #Don d JOIN dbo.v_RB_TienHoaDon h ON h.MaHD=d.MaHD
 UNION ALL
 SELECT d.MaHD*2-1,d.MaHD,N'VNPAY',N'THAT_BAI',h.ThucTra,CONCAT('FIT-',d.MaHD,'-1')
 FROM #Don d JOIN dbo.v_RB_TienHoaDon h ON h.MaHD=d.MaHD WHERE d.Dich=N'DA_THANH_TOAN' AND d.MaHD%11=0;
 UPDATE h SET TrangThaiHD=d.Dich,ThanhToanLuc=CASE WHEN d.Dich=N'DA_THANH_TOAN' THEN d.Luc END
 FROM dbo.HOA_DON h JOIN #Don d ON d.MaHD=h.MaHD WHERE d.Dich<>N'CHO_THANH_TOAN';

 -- Trigger xuất hàng dùng giờ hệ thống cho CapNhatLuc. Chốt lại đúng thời điểm
 -- bán cuối trong bộ thử để toàn bộ dữ liệu, kể cả cột này, tái lập được.
 UPDATE k SET CapNhatLuc=x.Luc FROM dbo.TON_KHO k JOIN
 (SELECT h.MaCN,c.MaSP,MAX(h.ThanhToanLuc) AS Luc FROM dbo.HOA_DON h
  JOIN dbo.CHI_TIET_HOA_DON c ON c.MaHD=h.MaHD WHERE h.TrangThaiHD=N'DA_THANH_TOAN' AND c.MaSP IS NOT NULL
  GROUP BY h.MaCN,c.MaSP) x ON x.MaCN=k.MaCN AND x.MaSP=k.MaSP;

 -- Lịch PT: ba buổi mỗi gói. Xếp theo chi nhánh/ngày, sáu HLV song song.
 -- Buổi tương lai ở trạng thái đã đặt; buổi hủy không sinh check-in.
 SELECT g.MaGoiMua,h.MaHV,h.MaCN,h.r,v.Buoi,h.MaHV*10+v.Buoi AS MaLichPT,
 CASE WHEN v.Buoi=3 AND h.MaHV%4=0 THEN N'DA_DAT'
      WHEN v.Buoi=2 AND h.MaHV%4=1 THEN N'DA_HUY' ELSE N'HOAN_THANH' END AS Dich,
 CASE WHEN v.Buoi=3 AND h.MaHV%4=0 THEN DATEADD(day,1+h.r%12,CONVERT(date,@Chot))
      ELSE CONVERT(date,DATEADD(day,7*v.Buoi,h.NgayMua)) END AS Ngay
 INTO #Buoi FROM dbo.v_RB_Goi g JOIN #HoiVien h ON h.MaHV=g.MaHV
 CROSS JOIN (VALUES(1),(2),(3)) v(Buoi) WHERE g.NhomSuDung='PT';
 ;WITH slots AS (
 SELECT *,ROW_NUMBER() OVER(PARTITION BY MaCN,Ngay ORDER BY MaLichPT)-1 AS slot FROM #Buoi)
 SELECT MaLichPT,MaGoiMua,MaHV,MaCN,Dich,r,MaCN*100+1+slot%6 AS MaHLV,
 DATEADD(minute,420+60*CONVERT(int,slot/6),TODATETIMEOFFSET(CONVERT(datetime2(0),Ngay),'+07:00')) AS BatDau
 INTO #PT FROM slots;
 IF EXISTS(SELECT 1 FROM #PT WHERE DATEPART(hour,BatDau)>20)
    THROW 51304,N'Hết khung giờ HLV ở quy mô này.',1;
 INSERT dbo.LICH_PT(MaLichPT,MaGoiMua,MaNVHLV,MaCNDienRa,BatDau,KetThuc,TrangThaiPT)
 SELECT MaLichPT,MaGoiMua,MaHLV,MaCN,BatDau,DATEADD(minute,50,BatDau),N'DA_DAT' FROM #PT;

 -- Khách tự do ghé 2, 6 hoặc 12 lần. Các ngày 7/14/21 dành cho PT.
 CREATE TABLE #Vao(MaCheckIn bigint PRIMARY KEY, MaHV bigint NOT NULL, MaCN bigint NOT NULL,
     MaGoiMua bigint NULL, MaLichPT bigint NULL, GioVao datetimeoffset(0) NOT NULL);
 INSERT #Vao(MaCheckIn,MaHV,MaCN,MaGoiMua,MaLichPT,GioVao)
 SELECT h.MaHV*100+n.n AS MaCheckIn,h.MaHV,
 CASE WHEN n.n=2 AND h.MaHV%8=0 THEN 1+h.MaCN%12 ELSE h.MaCN END AS MaCN,
 g.MaGoiMua,CONVERT(bigint,NULL) AS MaLichPT,
 DATEADD(minute,CASE WHEN n.n%3=0 THEN 390 ELSE 1050 END+(h.r%60),
   DATEADD(day,((n.n-1)/3)*7+1+2*((n.n-1)%3),h.NgayMua)) AS GioVao
 FROM #HoiVien h JOIN dbo.v_RB_Goi g ON g.MaHV=h.MaHV AND g.NhomSuDung='TU_DO'
 JOIN #So n ON n.n<=CASE WHEN h.MaHV%5=0 THEN 12 WHEN h.MaHV%3=0 THEN 2 ELSE 6 END;
 INSERT #Vao(MaCheckIn,MaHV,MaCN,MaGoiMua,MaLichPT,GioVao)
 SELECT MaHV*100+50+MaLichPT%10,MaHV,MaCN,NULL,MaLichPT,DATEADD(minute,-5,BatDau)
 FROM #PT WHERE Dich=N'HOAN_THANH';
 INSERT #Vao(MaCheckIn,MaHV,MaCN,MaGoiMua,MaLichPT,GioVao)
 SELECT h.MaHV*100+99,h.MaHV,h.MaCN,g.MaGoiMua,NULL,DATEADD(minute,-h.r%45,@Chot)
 FROM #HoiVien h JOIN dbo.v_RB_Goi g ON g.MaHV=h.MaHV AND g.NhomSuDung='TU_DO' WHERE h.MaHV%30=0;
 INSERT dbo.LUOT_CHECK_IN(MaCheckIn,MaHV,MaCN,GioVao,GioRa,ThietBi)
 SELECT MaCheckIn,MaHV,MaCN,GioVao,CASE WHEN MaCheckIn%100<>99 THEN DATEADD(minute,65,GioVao) END,
 CONCAT('QR-',MaCN,'-',1+MaHV%3) FROM #Vao;
 INSERT dbo.CHECK_IN_TU_DO(MaCheckIn,MaGoiMua)
 SELECT MaCheckIn,MaGoiMua FROM #Vao WHERE MaGoiMua IS NOT NULL;
 INSERT dbo.CHECK_IN_PT(MaCheckIn,MaLichPT)
 SELECT MaCheckIn,MaLichPT FROM #Vao WHERE MaLichPT IS NOT NULL;
 UPDATE p SET TrangThaiPT=x.Dich FROM dbo.LICH_PT p JOIN #PT x ON x.MaLichPT=p.MaLichPT WHERE x.Dich<>N'DA_DAT';

 INSERT dbo.SU_DUNG_DICH_VU(MaSuDung,MaGoiMua,MaCN,ThoiDiem,SoLuotTru)
 SELECT h.MaHV,g.MaGoiMua,h.MaCN,DATEADD(hour,12,DATEADD(day,4,h.NgayMua)),1
 FROM #HoiVien h JOIN dbo.v_RB_Goi g ON h.MaHV=g.MaHV WHERE g.MaGoi=5;
 INSERT dbo.DANH_GIA_PT(MaLichPT,SoSao,NhanXet,ThoiDiemDG)
 SELECT MaLichPT,3+r%3,CASE WHEN r%2=0 THEN N'Hướng dẫn rõ ràng' END,DATEADD(minute,90,BatDau)
 FROM #PT WHERE Dich=N'HOAN_THANH' AND MaLichPT%10=1;
 -- Hiệu chỉnh một số lượt đóng, ghi nhận người thực hiện, thời điểm và lý do cố định.
 UPDATE i SET GioRa=DATEADD(minute,5,i.GioRa) FROM dbo.LUOT_CHECK_IN i
 WHERE i.MaCheckIn%100=1 AND i.MaHV%12=0;
 INSERT dbo.NHAT_KY_SUA_CHECK_IN(MaCheckIn,LanSua,MaNVSua,SuaLuc,LyDo)
 SELECT MaCheckIn,1,MaCN*100,DATEADD(minute,10,GioRa),N'Đối chiếu cửa ra, điều chỉnh giờ quét'
 FROM dbo.LUOT_CHECK_IN WHERE MaCheckIn%100=1 AND MaHV%12=0;

 -- Đối soát trước COMMIT. Lỗi ở bất kỳ bước nào đều hủy cả lần nạp.
 EXEC dbo.usp_RB_KiemHoaDon;
 EXEC dbo.usp_RB_KiemCapGoi;
 EXEC dbo.usp_RB_KiemDiem;
 EXEC dbo.usp_RB_KiemQuyen;
 EXEC dbo.usp_RB_KiemHang;
 EXEC dbo.usp_RB_KiemNhanSu;
 IF (SELECT COUNT(*) FROM dbo.CHI_NHANH)<>12 OR (SELECT COUNT(*) FROM dbo.HOI_VIEN)<>@N
 OR (SELECT COUNT(*) FROM dbo.HOA_DON)<>2*@N OR (SELECT COUNT(*) FROM dbo.LICH_PT)<>(SELECT COUNT(*) FROM #PT)
 OR (SELECT COUNT(*) FROM dbo.LUOT_CHECK_IN)<>(SELECT COUNT(*) FROM #Vao)
    THROW 51305,N'Số dòng thực tế khác kế hoạch sinh.',1;
 IF EXISTS (SELECT 1 FROM dbo.LUOT_CHECK_IN i LEFT JOIN dbo.CHECK_IN_TU_DO f ON i.MaCheckIn=f.MaCheckIn
    LEFT JOIN dbo.CHECK_IN_PT p ON i.MaCheckIn=p.MaCheckIn
    WHERE (f.MaCheckIn IS NULL AND p.MaCheckIn IS NULL) OR (f.MaCheckIn IS NOT NULL AND p.MaCheckIn IS NOT NULL))
    THROW 51306,N'RB-22: sai số loại chi tiết check-in.',1;
 IF EXISTS (SELECT 1 FROM dbo.TON_KHO k OUTER APPLY (
    SELECT SUM(c.SoLuong) AS Xuat FROM dbo.CHI_TIET_HOA_DON c JOIN dbo.HOA_DON h ON h.MaHD=c.MaHD
    WHERE c.MaSP=k.MaSP AND h.MaCN=k.MaCN AND h.TrangThaiHD=N'DA_THANH_TOAN') v
    WHERE k.SoLuongTon<>@TonDau-COALESCE(v.Xuat,0))
    THROW 51307,N'Số tồn cuối không khớp lượng bán đã thanh toán.',1;

 CREATE TABLE #KetQua(TenBang sysname PRIMARY KEY,SoDong bigint NOT NULL,SHA256 varchar(64) NULL);
 -- Hash trên toàn bộ cột theo thứ tự khóa chính, kể cả khóa ghép.
 DECLARE @Bang sysname,@Order nvarchar(max),@Sql nvarchar(max);
 DECLARE bang CURSOR LOCAL FAST_FORWARD FOR
 SELECT name FROM sys.tables WHERE schema_id=SCHEMA_ID(N'dbo') AND name IN (
    N'CHI_NHANH',N'SAN_PHAM',N'KINH_DOANH_SAN_PHAM',N'SP_CHINH_SACH_HOA_HONG',
    N'TON_KHO',N'DICH_VU',N'CHI_NHANH_DICH_VU',N'GOI_DICH_VU',
    N'HANG_HOI_VIEN',N'HOI_VIEN',N'LICH_SU_HANG',N'NHAN_VIEN',
    N'HOA_DON',N'GIAO_DICH_THANH_TOAN',N'CHI_TIET_HOA_DON',N'GOI_DA_MUA',
    N'SU_DUNG_DICH_VU',N'LICH_PT',N'LUOT_CHECK_IN',N'CHECK_IN_TU_DO',
    N'CHECK_IN_PT',N'NHAT_KY_SUA_CHECK_IN',N'DANH_GIA_PT',N'GIAO_DICH_DIEM',
    N'NV_CHINH_SACH_HOA_HONG',N'LICH_SU_LUONG',N'LICH_SU_CONG_TAC'
 ) ORDER BY name;
 OPEN bang;
 FETCH NEXT FROM bang INTO @Bang;
 WHILE @@FETCH_STATUS=0
 BEGIN
   SELECT @Order=STUFF((SELECT ','+QUOTENAME(c.name)
      FROM sys.indexes ix JOIN sys.index_columns ic ON ic.object_id=ix.object_id AND ic.index_id=ix.index_id
      JOIN sys.columns c ON c.object_id=ic.object_id AND c.column_id=ic.column_id
      WHERE ix.object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@Bang)) AND ix.is_primary_key=1 AND ic.key_ordinal>0
      ORDER BY ic.key_ordinal FOR XML PATH(''),TYPE).value('.','nvarchar(max)'),1,1,'');
   SET @Sql=N'INSERT #KetQua SELECT @Ten,COUNT_BIG(*),'+
     CASE WHEN @TinhHash=1 THEN N'CONVERT(varchar(64),HASHBYTES(''SHA2_256'',(SELECT * FROM dbo.'
       +QUOTENAME(@Bang)+N' ORDER BY '+@Order+N' FOR JSON PATH,INCLUDE_NULL_VALUES)),2)'
       ELSE N'NULL' END+N' FROM dbo.'+QUOTENAME(@Bang)+N';';
   EXEC sys.sp_executesql @Sql,N'@Ten sysname',@Ten=@Bang;
   FETCH NEXT FROM bang INTO @Bang;
 END;
 CLOSE bang;
 DEALLOCATE bang;
 IF (SELECT COUNT(*) FROM #KetQua)<>27 OR EXISTS (SELECT 1 FROM #KetQua WHERE SoDong=0)
    THROW 51308,N'Chưa có dữ liệu ở đủ 27 bảng FitLife Hub.',1;
 -- Số dự kiến tính từ quy tắc sinh; số thực tế lấy từ COUNT_BIG(*) ở trên.
 DECLARE @ThongKe TABLE(TenBang sysname PRIMARY KEY, [SMALL] bigint, [MEDIUM] bigint, [LARGE] bigint);
 INSERT @ThongKe VALUES
 (N'CHI_NHANH', 12, 12, 12),
 (N'SAN_PHAM', 12, 12, 12),
 (N'KINH_DOANH_SAN_PHAM', 144, 144, 144),
 (N'SP_CHINH_SACH_HOA_HONG', 144, 144, 144),
 (N'TON_KHO', 144, 144, 144),
 (N'DICH_VU', 5, 5, 5),
 (N'CHI_NHANH_DICH_VU', 60, 60, 60),
 (N'GOI_DICH_VU', 6, 6, 6),
 (N'HANG_HOI_VIEN', 3, 3, 3),
 (N'HOI_VIEN', 120, 600, 2400),
 (N'LICH_SU_HANG', 160, 800, 3200),
 (N'NHAN_VIEN', 84, 84, 84),
 (N'HOA_DON', 240, 1200, 4800),
 (N'GIAO_DICH_THANH_TOAN', 259, 1301, 5203),
 (N'CHI_TIET_HOA_DON', 304, 1520, 6080),
 (N'GOI_DA_MUA', 184, 920, 3680),
 (N'SU_DUNG_DICH_VU', 24, 120, 480),
 (N'LICH_PT', 120, 600, 2400),
 (N'LUOT_CHECK_IN', 840, 4200, 16800),
 (N'CHECK_IN_TU_DO', 740, 3700, 14800),
 (N'CHECK_IN_PT', 100, 500, 2000),
 (N'NHAT_KY_SUA_CHECK_IN', 10, 50, 200),
 (N'DANH_GIA_PT', 40, 200, 800),
 (N'GIAO_DICH_DIEM', 222, 1110, 4440),
 (N'NV_CHINH_SACH_HOA_HONG', 12, 12, 12),
 (N'LICH_SU_LUONG', 84, 84, 84),
 (N'LICH_SU_CONG_TAC', 84, 84, 84);
 IF EXISTS (SELECT 1 FROM @ThongKe t LEFT JOIN #KetQua k ON k.TenBang=t.TenBang
            WHERE k.TenBang IS NULL OR k.SoDong<>CASE @QuyMo WHEN 'SMALL' THEN t.[SMALL] WHEN 'MEDIUM' THEN t.[MEDIUM] ELSE t.[LARGE] END)
 BEGIN
   SELECT t.TenBang,e.SoDongDuKien,k.SoDong FROM @ThongKe t LEFT JOIN #KetQua k ON k.TenBang=t.TenBang
   CROSS APPLY (VALUES(CASE @QuyMo WHEN 'SMALL' THEN t.[SMALL] WHEN 'MEDIUM' THEN t.[MEDIUM] ELSE t.[LARGE] END)) e(SoDongDuKien)
   WHERE k.TenBang IS NULL OR k.SoDong<>e.SoDongDuKien;
   THROW 51309,N'Số dòng thực tế lệch kế hoạch. Xem các bảng được liệt kê trước lỗi.',1;
 END;
 COMMIT;
 SELECT @QuyMo AS QuyMo,@Seed AS Seed,@Chot AS MocBaoCao,k.TenBang,e.SoDongDuKien,k.SoDong,k.SoDong-e.SoDongDuKien AS ChenhLech,k.SHA256
 FROM #KetQua k JOIN @ThongKe t ON t.TenBang=k.TenBang
 CROSS APPLY (VALUES(CASE @QuyMo WHEN 'SMALL' THEN t.[SMALL] WHEN 'MEDIUM' THEN t.[MEDIUM] ELSE t.[LARGE] END)) e(SoDongDuKien)
 ORDER BY k.TenBang;
 SELECT b.MaCN,b.TenCN,h.SoHoaDon,p.SoLichPT,i.SoCheckIn FROM dbo.CHI_NHANH b
 CROSS APPLY (SELECT COUNT(*) AS SoHoaDon FROM dbo.HOA_DON h WHERE h.MaCN=b.MaCN) h
 CROSS APPLY (SELECT COUNT(*) AS SoLichPT FROM dbo.LICH_PT p WHERE p.MaCNDienRa=b.MaCN) p
 CROSS APPLY (SELECT COUNT(*) AS SoCheckIn FROM dbo.LUOT_CHECK_IN i WHERE i.MaCN=b.MaCN) i ORDER BY b.MaCN;
 DROP TABLE #KetQua,#Vao,#PT,#Buoi,#Don,#HoiVien,#So;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 THROW;
END CATCH;
