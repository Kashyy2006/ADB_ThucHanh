"""Generate reproducible SQL cases and the eight baseline workloads."""
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
register="EXEC dbo.usp_TV2_DangKyHoiVien 900000001,'999900000001',N'TV2 Test','0900000001','19900101','20251216';"
invoice="EXEC dbo.usp_TV2_LapHoaDon 900000001,900000001,1,100,'2025-12-16T06:55:00+07:00',N'[{\"SoDong\":1,\"MaGoi\":1,\"SoLuong\":1},{\"SoDong\":2,\"MaGoi\":4,\"SoLuong\":1}]';"
payment="EXEC dbo.usp_TV2_XacNhanThanhToan 900000001,900000001,N'TIEN_MAT',2850000,'2025-12-16T07:00:00+07:00';"
goi="DECLARE @gym bigint=(SELECT MaGoiMua FROM dbo.v_RB_Goi WHERE MaHD=900000001 AND NhomSuDung='TU_DO'), @pt bigint=(SELECT MaGoiMua FROM dbo.v_RB_Goi WHERE MaHD=900000001 AND NhomSuDung='PT');"
fixture='\n'.join([register,invoice,payment,goi])
book="EXEC dbo.usp_TV2_DatLichPT 900000001,900000001,@pt,101,1,'2025-12-17T08:00:00+07:00','2025-12-17T09:00:00+07:00';"
checkin="EXEC dbo.usp_TV2_CheckIn 900000001,900000001,1,'2025-12-17T07:45:00+07:00',N'QR-TV2',@gym,NULL;"
checkout="EXEC dbo.usp_TV2_CheckOut 900000001,900000001,1,'2025-12-17T09:00:00+07:00';"
cases=[]
def case(name,body,error=0): cases.append((name,body,error))
case('DK01 - đăng ký và retry không mở hai kỳ hạng',register+'\n'+register+"\nIF (SELECT COUNT(*) FROM dbo.LICH_SU_HANG WHERE MaHV=900000001)<>1 THROW 51999,N'Sai số kỳ Silver',1;")
case('DK02 - trùng CCCD',register+"\nEXEC dbo.usp_TV2_DangKyHoiVien 900000002,'999900000001',N'Test 2','0900000002','19900101','20251216';",51403)
case('DK03 - ngày sinh sau ngày đăng ký',"EXEC dbo.usp_TV2_DangKyHoiVien 900000001,'999900000001',N'Test','0900000001','20260101','20251216';",51402)
case('HD01 - giá do DB lấy, retry không nhân dòng',register+'\n'+invoice+'\n'+invoice+"\nIF (SELECT COUNT(*) FROM dbo.CHI_TIET_HOA_DON WHERE MaHD=900000001)<>2 THROW 51999,N'Sai số dòng hóa đơn',1;")
case('HD02 - JSON rỗng',register+"\nEXEC dbo.usp_TV2_LapHoaDon 900000001,900000001,1,100,'2025-12-16T06:55:00+07:00',N'[]';",51404)
case('HD03 - dòng chọn cả gói và sản phẩm',register+"\nEXEC dbo.usp_TV2_LapHoaDon 900000001,900000001,1,100,'2025-12-16T06:55:00+07:00',N'[{\"SoDong\":1,\"MaGoi\":1,\"MaSP\":1,\"SoLuong\":1}]';",51404)
case('TT01 - trả tiền và retry không cấp gói/cộng điểm hai lần',fixture+'\n'+payment+"\nIF (SELECT COUNT(*) FROM dbo.GOI_DA_MUA WHERE MaHD=900000001)<>2 OR (SELECT COUNT(*) FROM dbo.GIAO_DICH_DIEM WHERE MaHD=900000001)<>1 THROW 51999,N'Tác động thanh toán bị lặp',1;")
case('TT02 - số tiền sai, rollback toàn bộ',register+'\n'+invoice+"\nEXEC dbo.usp_TV2_XacNhanThanhToan 900000001,900000001,N'TIEN_MAT',1,'2025-12-16T07:00:00+07:00';",51046)
case('TT03 - retry cùng mã nhưng thông tin khác',fixture+"\nEXEC dbo.usp_TV2_XacNhanThanhToan 900000001,900000001,N'THE',2850000,'2025-12-16T07:00:00+07:00',N'OTHER';",51052)
case('TT04 - thiếu tồn rollback khoản thu và trạng thái',register+"\nEXEC dbo.usp_TV2_LapHoaDon 900000001,900000001,1,100,'2025-12-16T06:55:00+07:00',N'[{\"SoDong\":1,\"MaSP\":1,\"SoLuong\":999999}]';\nDECLARE @t numeric(16,2)=(SELECT ThucTra FROM dbo.v_RB_TienHoaDon WHERE MaHD=900000001); EXEC dbo.usp_TV2_XacNhanThanhToan 900000001,900000001,N'TIEN_MAT',@t,'2025-12-16T07:00:00+07:00';",51041)
case('PT01 - đặt và retry giữ đúng một buổi',fixture+'\n'+book+'\n'+book+"\nIF (SELECT SoBuoiPT FROM dbo.v_RB_LuotGoi WHERE MaGoiMua=@pt)<>1 THROW 51999,N'Đếm trùng buổi PT',1;")
case('PT02 - trùng giờ HLV/hội viên',fixture+'\n'+book+"\nEXEC dbo.usp_TV2_DatLichPT 900000002,900000001,@pt,101,1,'2025-12-17T08:30:00+07:00','2025-12-17T09:30:00+07:00';",51409)
case('PT03 - ngoài giờ mở cửa',fixture+"\nEXEC dbo.usp_TV2_DatLichPT 900000001,900000001,@pt,101,1,'2025-12-17T23:00:00+07:00','2025-12-18T00:00:00+07:00';",51028)
case('PT04 - sai chủ gói',fixture+"\nEXEC dbo.usp_TV2_DatLichPT 900000001,1,@pt,101,1,'2025-12-17T08:00:00+07:00','2025-12-17T09:00:00+07:00';",51408)
case('PT05 - hết 6 buổi',fixture+"\nDECLARE @i int=1; WHILE @i<=7 BEGIN DECLARE @id bigint=900000000+@i,@bd datetimeoffset(0)=DATEADD(day,@i,CAST('2025-12-17T08:00:00+07:00' AS datetimeoffset(0))),@kt datetimeoffset(0)=DATEADD(day,@i,CAST('2025-12-17T09:00:00+07:00' AS datetimeoffset(0))); EXEC dbo.usp_TV2_DatLichPT @id,900000001,@pt,101,1,@bd,@kt; SET @i+=1; END;",51408)
case('PT06 - hủy trả buổi, retry không trả hai lần',fixture+'\n'+book+"\nEXEC dbo.usp_TV2_ChuyenTrangThaiPT 900000001,900000001,N'DA_HUY'; EXEC dbo.usp_TV2_ChuyenTrangThaiPT 900000001,900000001,N'DA_HUY'; IF (SELECT SoBuoiPT FROM dbo.v_RB_LuotGoi WHERE MaGoiMua=@pt)<>0 THROW 51999,N'Không trả buổi giữ',1;")
case('PT07 - hoàn thành thiếu check-in',fixture+'\n'+book+"\nEXEC dbo.usp_TV2_ChuyenTrangThaiPT 900000001,900000001,N'HOAN_THANH';",51035)
ptin="EXEC dbo.usp_TV2_CheckIn 900000001,900000001,1,'2025-12-17T07:55:00+07:00',N'QR-PT',NULL,900000001;"
case('PT08 - hoàn thành không trừ buổi lần hai',fixture+'\n'+book+'\n'+ptin+"\nEXEC dbo.usp_TV2_ChuyenTrangThaiPT 900000001,900000001,N'HOAN_THANH'; EXEC dbo.usp_TV2_ChuyenTrangThaiPT 900000001,900000001,N'HOAN_THANH'; IF (SELECT SoBuoiPT FROM dbo.v_RB_LuotGoi WHERE MaGoiMua=@pt)<>1 OR EXISTS(SELECT 1 FROM dbo.SU_DUNG_DICH_VU WHERE MaGoiMua=@pt) THROW 51999,N'Trừ buổi hai lần',1;")
case('CI01 - check-in tự do và retry',fixture+'\n'+checkin+'\n'+checkin+"\nIF (SELECT COUNT(*) FROM dbo.LUOT_CHECK_IN WHERE MaHV=900000001)<>1 THROW 51999,N'Trùng check-in',1;")
case('CI02 - lượt mở ở chi nhánh khác',fixture+'\n'+checkin+"\nEXEC dbo.usp_TV2_CheckIn 900000002,900000001,2,'2025-12-17T08:00:00+07:00',N'QR-2',@gym,NULL;",51412)
case('CI03 - gói hết hạn',fixture+"\nEXEC dbo.usp_TV2_CheckIn 900000001,900000001,1,'2027-01-01T08:00:00+07:00',N'QR-TV2',@gym,NULL;",51413)
case('CI04 - nguồn quyền không độc quyền',fixture+"\nEXEC dbo.usp_TV2_CheckIn 900000001,900000001,1,'2025-12-17T08:00:00+07:00',N'QR-TV2',@gym,900000001;",51411)
case('CO01 - đóng lượt và retry',fixture+'\n'+checkin+'\n'+checkout+'\n'+checkout+"\nIF EXISTS(SELECT 1 FROM dbo.LUOT_CHECK_IN WHERE MaHV=900000001 AND GioRa IS NULL) THROW 51999,N'Lượt chưa đóng',1;")
case('CO02 - giờ ra trước giờ vào',fixture+'\n'+checkin+"\nEXEC dbo.usp_TV2_CheckOut 900000001,900000001,1,'2025-12-17T07:00:00+07:00';",51414)
case('CO03 - retry giờ ra khác',fixture+'\n'+checkin+'\n'+checkout+"\nEXEC dbo.usp_TV2_CheckOut 900000001,900000001,1,'2025-12-17T10:00:00+07:00';",51414)
case('DT01 - khoảng báo cáo sai',"EXEC dbo.usp_TV2_DoanhThu 1,'2025-12-17T00:00:00+07:00','2025-12-16T00:00:00+07:00';",51415)
out=['-- TV2: chạy sau 01/02/03/04, trên database THỬ NGHIỆM. Không để transaction mở.',
"SET NOCOUNT ON; SET XACT_ABORT ON;",
"IF @@TRANCOUNT<>0 THROW 51999,N'Hãy đóng transaction trước khi chạy test.',1;",
"IF EXISTS(SELECT 1 FROM dbo.HOI_VIEN WHERE MaHV=900000001) THROW 51999,N'Mã fixture đã bị sử dụng.',1;",
"CREATE TABLE #KQ(MaTest nvarchar(180),MongDoi int,ThucTe int,KetQua varchar(8),ChiTiet nvarchar(2048));"]
for name,body,expected in cases:
    body=body.replace("'","''")
    out.append(f"""DECLARE @err int=0,@msg nvarchar(2048)=N'';
BEGIN TRY
 BEGIN TRAN;
 EXEC sys.sp_executesql N'{body}';
 IF XACT_STATE()<>0 ROLLBACK;
END TRY BEGIN CATCH
 SELECT @err=ERROR_NUMBER(),@msg=ERROR_MESSAGE();
 IF XACT_STATE()<>0 ROLLBACK;
END CATCH;
IF EXISTS(SELECT 1 FROM dbo.HOI_VIEN WHERE MaHV=900000001)
 OR EXISTS(SELECT 1 FROM dbo.HOA_DON WHERE MaHD=900000001)
 OR EXISTS(SELECT 1 FROM dbo.GIAO_DICH_THANH_TOAN WHERE MaGD=900000001)
 SELECT @err=51998,@msg=N'Rollback còn để lại fixture';
INSERT #KQ VALUES(N'{name}',{expected},@err,CASE WHEN @err={expected} THEN 'PASS' ELSE 'FAIL' END,@msg);
GO""")
out.append("SELECT * FROM #KQ ORDER BY MaTest; IF EXISTS(SELECT 1 FROM #KQ WHERE KetQua='FAIL') THROW 51999,N'Có kiểm thử không đạt; xem bảng kết quả.',1; DROP TABLE #KQ;\nGO")
(ROOT/'tests/04_procedures_tests.sql').write_text('\n'.join(out),encoding='utf8')
transactions=[
 ('T01','Tra cứu hồ sơ và quyền gói','',"DECLARE @cccd varchar(12)=(SELECT CCCD FROM dbo.HOI_VIEN WHERE MaHV=1); EXEC dbo.usp_TV2_TraCuuHoiVien @cccd,'2025-12-15T20:00:00+07:00';"),
 ('T02','Đăng ký hội viên','',register),
 ('T03','Lập hóa đơn',register,invoice),
 ('T04','Xác nhận thanh toán',register+'\n'+invoice,payment),
 ('T05','Đặt lịch PT',fixture,book),
 ('T06','Check-in',fixture,checkin),
 ('T07','Check-out',fixture+'\n'+checkin,checkout),
 ('T08','Báo cáo doanh thu','',"EXEC dbo.usp_TV2_DoanhThu 1,'2025-01-01T00:00:00+07:00','2026-01-01T00:00:00+07:00';")]
out=['''/* FitLife Hub - TV2 - Nhiệm vụ 5. Tám giao tác gồm hai đọc và sáu ghi.
Chạy sau 04 trên DB thử nghiệm. Mỗi block dựng fixture ngoài vùng đo, ROLLBACK sau đo.
Trong SSMS bật Include Actual Execution Plan (Ctrl+M), lưu Messages và .sqlplan.
SQL Server không hỗ trợ EXPLAIN (ANALYZE, BUFFERS). Dùng STATISTICS IO/TIME + XML.
tools/measure_baseline.ps1 chạy warm-up và 3 lượt đo, xuất XML, log và CSV.
Không thêm chỉ mục tuning trước lần baseline. Không DBCC DROPCLEANBUFFERS.
Các thao tác ghi bên dưới là EXEC trực tiếp; SQL DML và logic JOIN ở 04_procedures.sql,
các tác động gián tiếp ở trigger 02_constraints .sql, không lặp DML ở đây.
*/
SET NOCOUNT ON; SET XACT_ABORT ON;
IF @@TRANCOUNT<>0 THROW 51999,N'Hãy đóng transaction trước khi benchmark.',1;
GO''']
for tid,name,setup,work in transactions:
 out.append(f'''-- BEGIN {tid}
-- {tid}: {name}
BEGIN TRY
 BEGIN TRAN;
 {setup}
 PRINT N'MEASURE {tid}';
 DECLARE @TV2Start datetime2(7)=SYSUTCDATETIME();
 SET STATISTICS IO ON; SET STATISTICS TIME ON;
 {work}
 SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
 SELECT CAST(DATEDIFF_BIG(microsecond,@TV2Start,SYSUTCDATETIME())/1000.0 AS decimal(18,3)) AS TV2_WorkloadMs;
 ROLLBACK;
END TRY BEGIN CATCH
 SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
 IF XACT_STATE()<>0 ROLLBACK;
 THROW;
END CATCH;
-- END {tid}
GO''')
(ROOT/'05_queries.sql').write_text('\n\n'.join(out),encoding='utf8')
