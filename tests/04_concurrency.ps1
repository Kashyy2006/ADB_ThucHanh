param([string]$Server='.\MSSQLSERVER01',[string]$Database='FitLife_TV2_Concurrency_20261208')
# Cần DB thử riêng đã nạp 01/02/03/04; runner tạo dưới tên FitLife_TV2_*.
# Fixture được COMMIT để kiểm tra trạng thái sau hai phiên, giữ lại để đối chiếu.
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$cs="Server=$Server;Database=$Database;Integrated Security=true;TrustServerCertificate=true;Application Name=FitLife TV2 concurrency"
function Open-Db {$c=New-Object System.Data.SqlClient.SqlConnection $cs;$c.Open();return $c}
function Exec-Sql($connection,[string]$sql){$q=$connection.CreateCommand();$q.CommandTimeout=120;$q.CommandText=$sql;try{[void]$q.ExecuteNonQuery()}finally{$q.Dispose()}}
$setup=Open-Db
$results=New-Object 'System.Collections.Generic.List[object]'
try{
 Exec-Sql $setup @'
SET NOCOUNT ON; SET XACT_ABORT ON;
IF EXISTS(SELECT 1 FROM dbo.HOI_VIEN WHERE MaHV=910000001) THROW 51999,N'Fixture đã tồn tại; dùng DB concurrency mới.',1;
EXEC dbo.usp_TV2_DangKyHoiVien 910000001,'999910000001',N'Concurrent 1','0900000001','19900101','20251216';
EXEC dbo.usp_TV2_DangKyHoiVien 910000002,'999910000002',N'Concurrent 2','0900000002','19900101','20251216';
EXEC dbo.usp_TV2_LapHoaDon 910000001,910000001,1,100,'2025-12-16T06:55:00+07:00',N'[{"SoDong":1,"MaGoi":1,"SoLuong":1},{"SoDong":2,"MaGoi":4,"SoLuong":1}]';
EXEC dbo.usp_TV2_LapHoaDon 910000002,910000002,1,100,'2025-12-16T06:55:00+07:00',N'[{"SoDong":1,"MaGoi":1,"SoLuong":1},{"SoDong":2,"MaGoi":4,"SoLuong":1}]';
EXEC dbo.usp_TV2_XacNhanThanhToan 910000001,910000001,N'TIEN_MAT',2850000,'2025-12-16T07:00:00+07:00';
EXEC dbo.usp_TV2_XacNhanThanhToan 910000002,910000002,N'TIEN_MAT',2850000,'2025-12-16T07:00:00+07:00';
'@
 function Race([string]$name,[string]$aSql,[string]$bSql,[int]$expected,[string]$assertSql){
  $a=Open-Db;$b=Open-Db;$actual=0;$message='';$pending=$false
  try{
   Exec-Sql $a "BEGIN TRAN; $aSql"
   $q=$b.CreateCommand();$q.CommandTimeout=120;$q.CommandText=$bSql
   $async=$q.ExecuteNonQueryAsync()
   Start-Sleep -Milliseconds 250
   $pending=-not $async.IsCompleted
   Exec-Sql $a 'COMMIT;'
   try{[void]$async.GetAwaiter().GetResult()}catch{
    $ex=$_.Exception;while($ex.InnerException){$ex=$ex.InnerException}
    $actual=$ex.Number;$message=$ex.Message
   }finally{$q.Dispose()}
   Exec-Sql $setup $assertSql
   $ok=($actual -eq $expected -and $pending)
   $results.Add([pscustomobject]@{Case=$name;SessionA='COMMIT';SessionBExpected=$expected;SessionBActual=$actual;BWaitingBeforeACommit=$pending;Invariant='PASS';Result=$(if($ok){'PASS'}else{'FAIL'});Message=$message})
   Write-Output "$name : B=$actual expected=$expected waited=$pending"
  }finally{
   try{Exec-Sql $a 'IF @@TRANCOUNT>0 ROLLBACK;'}catch{}
   $a.Dispose();$b.Dispose()
  }
 }
 Race 'CC01 duplicate CCCD' "EXEC dbo.usp_TV2_DangKyHoiVien 910000003,'999910000003',N'A','0900000003','19900101','20251216';" "EXEC dbo.usp_TV2_DangKyHoiVien 910000004,'999910000003',N'B','0900000004','19900101','20251216';" 51403 "IF (SELECT COUNT(*) FROM dbo.HOI_VIEN WHERE CCCD='999910000003')<>1 THROW 51999,N'Trùng CCCD',1;"
 $gym="DECLARE @g bigint=(SELECT MaGoiMua FROM dbo.v_RB_Goi WHERE MaHD=910000001 AND NhomSuDung='TU_DO');"
 Race 'CC02 duplicate open check-in' "$gym EXEC dbo.usp_TV2_CheckIn 910000001,910000001,1,'2025-12-17T07:45:00+07:00',N'A',@g,NULL;" "$gym EXEC dbo.usp_TV2_CheckIn 910000002,910000001,2,'2025-12-17T07:45:00+07:00',N'B',@g,NULL;" 51412 "IF (SELECT COUNT(*) FROM dbo.LUOT_CHECK_IN WHERE MaHV=910000001 AND GioRa IS NULL)<>1 THROW 51999,N'Trùng lượt mở',1;"
 $pt1="DECLARE @p bigint=(SELECT MaGoiMua FROM dbo.v_RB_Goi WHERE MaHD=910000001 AND NhomSuDung='PT');"
 $pt2="DECLARE @p bigint=(SELECT MaGoiMua FROM dbo.v_RB_Goi WHERE MaHD=910000002 AND NhomSuDung='PT');"
 Race 'CC03 same trainer overlap' "$pt1 EXEC dbo.usp_TV2_DatLichPT 910000001,910000001,@p,101,1,'2025-12-18T08:00:00+07:00','2025-12-18T09:00:00+07:00';" "$pt2 EXEC dbo.usp_TV2_DatLichPT 910000002,910000002,@p,101,1,'2025-12-18T08:30:00+07:00','2025-12-18T09:30:00+07:00';" 51409 "IF EXISTS(SELECT 1 FROM dbo.LICH_PT WHERE MaLichPT=910000002) THROW 51999,N'Đặt trùng HLV',1;"
 Exec-Sql $setup "$pt2 DECLARE @i int=1; WHILE @i<=5 BEGIN DECLARE @id bigint=910000010+@i,@bd datetimeoffset(0)=DATEADD(day,@i,CAST('2025-12-19T08:00:00+07:00' AS datetimeoffset(0))),@kt datetimeoffset(0)=DATEADD(day,@i,CAST('2025-12-19T09:00:00+07:00' AS datetimeoffset(0))); EXEC dbo.usp_TV2_DatLichPT @id,910000002,@p,102,1,@bd,@kt; SET @i+=1; END;"
 Race 'CC04 last PT session' "$pt2 EXEC dbo.usp_TV2_DatLichPT 910000016,910000002,@p,102,1,'2025-12-25T08:00:00+07:00','2025-12-25T09:00:00+07:00';" "$pt2 EXEC dbo.usp_TV2_DatLichPT 910000017,910000002,@p,102,1,'2025-12-26T08:00:00+07:00','2025-12-26T09:00:00+07:00';" 51408 "$pt2 IF (SELECT SoBuoiPT FROM dbo.v_RB_LuotGoi WHERE MaGoiMua=@p)<>6 THROW 51999,N'Vượt số buổi',1;"
 foreach($id in @(910000011,910000013,910000014)){
  Exec-Sql $setup "EXEC dbo.usp_TV2_LapHoaDon $id,910000001,1,100,'2025-12-16T06:55:00+07:00',N'[{`"SoDong`":1,`"MaSP`":1,`"SoLuong`":1}]';"
 }
 Exec-Sql $setup 'UPDATE dbo.TON_KHO SET SoLuongTon=1 WHERE MaCN=1 AND MaSP=1;'
 $pay1="DECLARE @t numeric(16,2)=(SELECT ThucTra FROM dbo.v_RB_TienHoaDon WHERE MaHD=910000011); EXEC dbo.usp_TV2_XacNhanThanhToan 910000011,910000011,N'TIEN_MAT',@t,'2025-12-16T07:00:00+07:00';"
 Race 'CC05 duplicate payment callback' $pay1 $pay1 0 "IF (SELECT SoLuongTon FROM dbo.TON_KHO WHERE MaCN=1 AND MaSP=1)<>0 OR (SELECT COUNT(*) FROM dbo.GIAO_DICH_DIEM WHERE MaHD=910000011)<>1 THROW 51999,N'Thanh toán bị lặp',1;"
 Exec-Sql $setup 'UPDATE dbo.TON_KHO SET SoLuongTon=1 WHERE MaCN=1 AND MaSP=1;'
 $payA="DECLARE @t numeric(16,2)=(SELECT ThucTra FROM dbo.v_RB_TienHoaDon WHERE MaHD=910000013); EXEC dbo.usp_TV2_XacNhanThanhToan 910000013,910000013,N'TIEN_MAT',@t,'2025-12-16T07:00:00+07:00';"
 $payB=$payA.Replace('910000013','910000014')
 Race 'CC06 last stock item' $payA $payB 51041 "IF (SELECT SoLuongTon FROM dbo.TON_KHO WHERE MaCN=1 AND MaSP=1)<>0 OR EXISTS(SELECT 1 FROM dbo.GIAO_DICH_THANH_TOAN WHERE MaHD=910000014) OR NOT EXISTS(SELECT 1 FROM dbo.HOA_DON WHERE MaHD=910000014 AND TrangThaiHD=N'CHO_THANH_TOAN') THROW 51999,N'Bán vượt tồn hoặc rollback thiếu',1;"
 $results | Export-Csv -NoTypeInformation -Encoding utf8 (Join-Path $root 'results/04_concurrency.csv')
 if($results.Count -ne 6 -or ($results | Where-Object Result -ne 'PASS')){throw 'Concurrency test failed'}
}finally{$setup.Dispose()}
