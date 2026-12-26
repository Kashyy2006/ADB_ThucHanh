# Phan D: To chuc luu tru, Index va Toi uu (TV2 - Nhiem vu W2)

Tai lieu nay tom tat phan thiet ke vat ly cho FitLife Hub theo Step 2.2, Step 2.3 va Step 5 (Chapter 07). Toan bo cau lenh cai dat nam trong file `06_optimization.sql`. File chay noi tiep sau bo script `01` den `04`, khong sua truc tiep 27 bang goc hay file cua TV1.

## 1. Cach tiep can toi uu

Tu ket qua do PA0 o buoc truoc, tong so logical reads cho 8 giao tac T01 den T08 len toi 119.177 trang du lieu du tap SMALL chi co 4.157 dong. Ly do kha ro. Cac bang giao dich thieu index tren khoa ngoai, trong khi trigger cua bang hoa don va check-in lai quet toan bang moi lan them hoac sua mot dong.

Thay vi dap di viet lai toan bo 18 trigger hay chia partition phuc tap, minh chon cach lam vua suc va de bao tri hon. Huong nay tap trung vao 3 viec chinh: bo sung 10 Nonclustered Index hay dung, thu hep pham vi kiem tra o cac trigger nong nhat, va them mot bang tong hop doanh thu thang. Muc tieu la giam duoc khoang 60% luong I/O nhung van giu nguyen toan bo rang buoc nghiep vu.

## 2. Step 2.2 - To chuc luu tru (File Organizations)

### 2.1. Heap hay Clustered Index

Trong SQL Server, moi bang chi co toi da mot Clustered Index va du lieu cua bang duoc sap xep vat ly theo khoa do. Neu khong co Clustered Index, bang se nam o dang Heap (ghi lon xon, tim kiem phai quet ca bang).

Hien tai ca 27 bang trong `01_schema.sql` deu da khai bao `PRIMARY KEY` mac dinh la Clustered Index, nen khong co bang nao bi bo dang Heap. Cach luu tru nay kha hop ly voi dac trung cua FitLife Hub:

| Nhom bang | Cac bang tieu bieu | Khoa Clustered hien tai | Nhan xet doc/ghi |
| --- | --- | --- | --- |
| Danh muc it doi | `CHI_NHANH`, `DICH_VU`, `GOI_DICH_VU`, `SAN_PHAM`, `HANG_HOI_VIEN` | `MaCN`, `MaDV`, `MaGoi`, `MaSP`, `MaHang` | So dong rat it (tu 3 den 12 dong), nam gon trong vai trang RAM, giu nguyen. |
| Giao dich phat sinh nhieu | `HOA_DON`, `GOI_DA_MUA`, `LICH_PT`, `LUOT_CHECK_IN`, `GIAO_DICH_THANH_TOAN` | Khoa chinh `bigint` tang dan | Ghi moi luon roi vao cuoi cay B-Tree nen it bi tach trang (page split). Khi can loc theo cot khac se dung them Nonclustered Index. |
| Chi tiet theo cha | `CHI_TIET_HOA_DON` | `(MaHD, SoDong)` | Cac dong cua cung mot hoa don nam canh nhau tren dia, tinh tong tien hoa don rat loi. |
| Quan he N:M va lich su | `TON_KHO`, `CHI_NHANH_DICH_VU`, `LICH_SU_HANG`, `LICH_SU_LUONG`, `LICH_SU_CONG_TAC` | Khoa kep `(MaCN, MaSP)` hoac `(MaHV, HieuLucTu)` | Tra cuu theo chi nhanh hoac theo tung hoi vien/nhan vien khop luon voi thu tu luu tru. |

### 2.2. Filegroups

O quy mo do an hien tai (SMALL khoang 4.157 dong, LARGE tam vai chuc nghin dong), dat tat ca bang va index tren filegroup `PRIMARY` mac dinh la hop ly nhat. Cai dat nhanh, khong vuong duong dan o dia khi cac ban trong nhom chay thu tren may khac nhau.

Neu he thong chay that va du lieu phinh len nhieu trieu dong, nhom de xuat chia thanh 3 filegroup rieng: `FG_DATA` chua bang giao dich chinh, `FG_INDEX` tach rieng cac Nonclustered Index de giam tranh chap I/O, va `FG_ARCHIVE` de cat luot check-in voi hoa don cac nam cu.

## 3. Step 2.3 - Thiet ke Index va toi uu Trigger

### 3.1. Nguyen tac chon chi muc (Wish-list va Selectivity)

Minh lap danh sach index tu cac menh de `WHERE` va `JOIN` xuat hien nhieu nhat trong 8 giao tac T01-T08. Moi cot khoa ngoai (FK) hay tham gia noi bang deu duoc uu tien, vi SQL Server khong tu tao index cho FK.

Do chon loc (Index Selectivity) cung rat quan trong. Nhung cot co nhieu gia tri phan biet nhu `MaHV`, `MaHD`, `MaGoiMua`, `MaNVHLV` loc duoc it dong nen tao index rat hieu qua. Nguoc lai, cac cot chi co 2 den 3 gia tri nhu `GioiTinh`, `TrangThaiHD` hay `TrangThaiPT` neu dung mot minh se co do chon loc thap, vi vay minh chi ghep chung vao sau cot co do chon loc cao trong Composite Index.

Duoi day la 10 Nonclustered Index da cai trong `06_optimization.sql`:

| Ten Index | Bang | Cot khoa (+ INCLUDE) | Giao tac chinh | Ly do chon |
| --- | --- | --- | --- | --- |
| `IX_HOA_DON_MaHV` | `HOA_DON` | `(MaHV, TrangThaiHD, ThanhToanLuc)` INCLUDE `(GiamGia)` | T01, T02, T04 | Tra goi theo hoi vien va tinh chi tieu 12 thang khi xet hang. Co them `GiamGia` de tranh key lookup. |
| `IX_HOA_DON_DoanhThu` | `HOA_DON` | `(MaCN, TrangThaiHD, ThanhToanLuc)` INCLUDE `(GiamGia)` | T08 | Loc nhanh hoa don da thanh toan theo chi nhanh va khoang thoi gian bao cao. |
| `IX_GDTT_MaHD` | `GIAO_DICH_THANH_TOAN` | `(MaHD, TrangThaiGD)` INCLUDE `(SoTien)` | T03, T04 | Kiem tra giao dich thanh cong khop so tien voi hoa don ma khong quet ca bang. |
| `IX_GOI_DA_MUA_HoaDon` | `GOI_DA_MUA` | `(MaHD, SoDong)` | T01, T04, T05, T06 | Index cho FK tu `CHI_TIET_HOA_DON`, phuc vu view `v_RB_Goi` va kiem tra cap goi. |
| `IX_LICH_PT_MaGoiMua` | `LICH_PT` | `(MaGoiMua, TrangThaiPT)` | T01, T05, T06 | Dem so buoi PT chua huy trong `v_RB_LuotGoi` nhanh hon han. |
| `IX_LICH_PT_HLV_Gio` | `LICH_PT` | `(MaNVHLV, BatDau, KetThuc)` INCLUDE `(TrangThaiPT)` | T05 | Kiem tra trung lich giua cac buoi day cua cung mot HLV. |
| `IX_CHECK_IN_TU_DO_MaGoiMua` | `CHECK_IN_TU_DO` | `(MaGoiMua)` | T01, T04, T06 | Bang nay co so dong lon (740 o SMALL, 14.800 o LARGE), can index FK de dem luot khong bi scan. |
| `IX_CHECK_IN_PT_MaLichPT` | `CHECK_IN_PT` | `(MaLichPT)` | T05, T06 | Kiem tra nhanh mot lich PT da co luot check-in hay chua. |
| `IX_SU_DUNG_DV_MaGoiMua` | `SU_DUNG_DICH_VU` | `(MaGoiMua)` INCLUDE `(SoLuotTru)` | T01, T06 | Cong tong luot da tru theo tung goi trong `v_RB_LuotGoi`. |
| `IX_LUOT_CHECK_IN_CN_Gio` | `LUOT_CHECK_IN` | `(MaCN, GioVao, GioRa)` INCLUDE `(MaHV)` | T06, T07, bao cao | Ho tro tra cuu luot vao ra theo chi nhanh, gio va tinh ty le lap day. |

Mot luu y nho la bang `HOI_VIEN` da co san Unique Index tren `CCCD` va `LUOT_CHECK_IN` da co Filtered Unique Index `UX_RB_CheckInMo` tren `(MaHV) WHERE GioRa IS NULL`. Nhung cho do SQL Server da seek duoc san, nen minh khong tao them index trung lap de do ton phi ghi.

### 3.2. Toi uu pham vi kiem tra cua Trigger

Neu chi tao index thi chi giam duoc mot phan I/O. Van de lon hon nam o cho moi lan them 1 hoa don hay check-out 1 luot, trigger van goi thu tuc quet lai toan bo du lieu cu trong bang.

Trong `06_optimization.sql`, minh sua nhe 2 diem nong nhat:

1. Thu hep `usp_RB_KiemHoaDon` theo tung hoa don: them tham so tuy chon `@MaHD bigint = NULL`. Khi cac trigger `TR_RB_HOA_DON`, `TR_RB_CHI_TIET_HOA_DON` va `TR_RB_GIAO_DICH_THANH_TOAN` thay lenh vua chay chi dong vao dung 1 ma hoa don, chung se truyen `@MaHD` vao de chi kiem tra rieng hoa don do. Truong hop sua hang loat nhieu hoa don hoac chay `04_postcheck.sql` (khong truyen tham so), thu tuc van kiem tra toan bang nhu cu.
2. Cat bo lan quet thua o `TR_RB_LUOT_CHECK_IN`: khi hoi vien check-out, lenh `UPDATE` chi doi cot `GioRa`. Cac dieu kien trong `usp_RB_KiemQuyen` khong he dung toi `GioRa` (rang buoc `GioRa >= GioVao` da co `CHECK` constraint lo), nen trigger bo qua luon buoc goi kiem quyen. Tuong tu, luc vua `INSERT` dong cha vao `LUOT_CHECK_IN` ma chua co dong con o `CHECK_IN_TU_DO` hay `CHECK_IN_PT`, trigger cung bo qua vi trigger cua bang con se chay ngay sau do trong cung transaction.

Cac trigger khac va cac thu tuc kiem tra con lai duoc giu nguyen. Cach lam nay khong qua phuc tap, van giu dung 100% logic rang buoc ma giam duoc phan lon chi phi doc cua T03, T04, T06 va T07.

## 4. Step 5 - Du thua co kiem soat va Phan vung

Duoi day la danh gia tung ky thuat tu Step 5.1 den Step 5.7 va quyet dinh cho FitLife Hub.

### 4.1. Step 5.1 - Gop quan he 1:1

Trong schema co mot vai cap bang quan he 1:1 hoac 1:0..1 nhu `HOA_DON` voi `GIAO_DICH_DIEM`, `LICH_PT` voi `DANH_GIA_PT`, hay `LUOT_CHECK_IN` voi `CHECK_IN_TU_DO`/`CHECK_IN_PT`. Neu gop lai se do duoc mot phep JOIN.

Tuy nhien minh quyet dinh khong gop. Nhieu hoa don chua thanh toan se khong co diem, nhieu buoi PT khong co danh gia, nen gop bang se de lai rat nhieu o `NULL`. Ngoai ra gop bang con lam thay doi 27 bang goc va buoc phai viet lai nhieu trigger dang chay on.

### 4.2. Step 5.2 - Nhan ban cot khong phai khoa trong quan he 1:N

Co the luu san cot `TongTien`, `ThucTra` tren `HOA_DON` hoac `SoLuotCon` tren `GOI_DA_MUA` de doc phat co ngay. Doi lai, moi khi them/sua dong hoa don, dat lich PT hay huy lich, he thong phai viet them code dong bo gia tri.

Minh chon khong ap dung vao bang giao dich chinh. Chi can sai sot nho khi cap nhat la du lieu tien va so buoi se bi lech. Voi index da bo sung o Step 2.3, tinh truc tiep qua view hien tai da du nhanh.

### 4.3. Step 5.3 - Nhan ban khoa ngoai trong quan he 1:N

Bang `GOI_DA_MUA` hien muon biet chu so huu `MaHV` phai JOIN qua `CHI_TIET_HOA_DON` roi moi toi `HOA_DON`. Neu nhan ban cot `MaHV` xuong thang `GOI_DA_MUA`, truy van kiem tra quyen goi se gon hon nhieu.

Day la y tuong kha tot cho phien ban nang cap sau nay. O giai doan nay minh chua them cot vao `GOI_DA_MUA` de giu nguyen cau truc bang cua TV1, va dung cap index `IX_GOI_DA_MUA_HoaDon` + `IX_HOA_DON_MaHV` de bu lai toc do JOIN.

### 4.4. Step 5.4 - Nhan ban thuoc tinh trong quan he N:M

Cac bang trung gian nhu `CHI_NHANH_DICH_VU` hay `KINH_DOANH_SAN_PHAM` deu noi voi bang danh muc rat nho (`DICH_VU` 5 dong, `SAN_PHAM` 12 dong). Nhan ban `TenDV` hay `TenSP` vao bang trung gian hau nhu khong tiet kiem duoc I/O ma lai mat cong sua nhieu noi khi doi ten. Do do khong ap dung.

### 4.5. Step 5.5 - Dua nhom lap vao bang (Repeating groups)

Vi du gop tat ca mat hang cua mot hoa don thanh mot chuoi JSON luu ngay trong `HOA_DON`. Cach nay vi pham chuan 1NF, mat rang buoc khoa ngoai sang `GOI_DICH_VU` va `SAN_PHAM`, dong thoi rat kho thong ke doanh thu theo tung mat hang. Khong ap dung.

### 4.6. Step 5.6 - Tao bang tong hop (Extract tables)

Quan ly thuong xem bao cao doanh thu theo thang va chi nhanh. Neu moi lan mo dashboard deu tinh lai tu `HOA_DON` va `CHI_TIET_HOA_DON`, du lieu lon len se kha cham.

Minh ap dung ky thuat nay trong `06_optimization.sql` bang cach tao bang `TK_DOANH_THU_THANG` (khoa chinh `Nam, Thang, MaCN`) kem thu tuc `usp_TV2_CapNhatDoanhThuThang`. Thu tuc nay chay dinh ky cuoi ngay hoac cuoi thang de gom so lieu tu `v_RB_DoanhThu`. Bang nay nam doc lap nen khong anh huong toi 27 bang nghiep vu, nhung giup truy van doanh thu chi nhanh giam xuong con dung 2 logical reads.

### 4.7. Step 5.7 - Phan vung bang (Partitioning)

Phan vung ngang (Horizontal Partitioning) phu hop nhat voi 2 bang phinh nhanh theo thoi gian la `LUOT_CHECK_IN` (chia theo thang/nam cua `GioVao`) va `HOA_DON` (chia theo nam cua `ThanhToanLuc`). Khi bang co hang tram nghin den hang trieu dong, chia vung giup SQL Server chi doc dung phan vung cua ky bao cao (partition pruning) va de day du lieu cu sang luu tru rieng. O quy mo do an (duoi 20.000 dong cho moi bang ngay ca o muc LARGE), chi phi quan ly Partition Function/Scheme lon hon loi ich thuc te nen nhom chi de xuat lo trinh, chua cai dat cung.

Phan vung doc (Vertical Partitioning) thuong dung khi bang co qua nhieu cot hoac co cot van ban/anh rat nang it khi doc. Cac bang chinh cua FitLife chi co khoang 5 den 8 cot ngan gon, nen khong can tach doc.

## 5. Ket qua kiem thu va so sanh nhanh (PA0 vs PA1)

Minh da chay thu `06_optimization.sql` tren SQL Server 2025 (du lieu SMALL, seed 20602) va do lai bo 8 giao tac trong `05_queries.sql` (warm-up 1 lan, lay trung binh 3 luot do):

| Giao tac | PA0 Logical Reads | PA1 Logical Reads | Muc giam I/O | Ghi chu |
| --- | ---: | ---: | ---: | --- |
| T01 - Tra cuu hoi vien | 34 | 32 | -5.9% | Index FK giup bot scan cac bang dem luot |
| T02 - Dang ky hoi vien | 1.932 | 1.935 | +0.2% | Tang rat nhe do phi bao tri index khi ghi |
| T03 - Lap hoa don | 17.335 | 2.017 | -88.4% | Nho truyen `@MaHD` vao `usp_RB_KiemHoaDon` |
| T04 - Xac nhan thanh toan | 38.090 | 17.942 | -52.9% | Giam nua luong doc; phan con lai do kiem quyen/diem toan bang |
| T05 - Dat lich PT | 15.902 | 12.983 | -18.4% | Index tren `LICH_PT` va `GOI_DA_MUA` giam scan |
| T06 - Check-in | 30.502 | 12.366 | -59.5% | Bo lan quet thua o trigger bang cha + index FK |
| T07 - Check-out | 15.236 | 19 | -99.9% | Khong goi lai `usp_RB_KiemQuyen` khi chi sua `GioRa` |
| T08 - Bao cao doanh thu | 146 | 143 | -2.1% | Tren SMALL bang nho; dung `TK_DOANH_THU_THANG` chi con 2 reads |
| **Tong cong (T01-T08)** | **119.177** | **47.437** | **-60.2%** | Dat muc cai thien khoang 60% theo ke hoach |

Ve tinh dung dan cua du lieu, toan bo 26/26 ca test chuc nang (`tests/04_procedures_tests.sql`), 6/6 ca dong thoi (`tests/04_concurrency.ps1`) va `tests/04_postcheck.sql` deu PASS sau khi cai `06_optimization.sql`. Viec do day du tren ca 3 muc SMALL, MEDIUM, LARGE va ve bieu do so sanh se thuc hien tiep o buoc W4 (`08_benchmark.sql`).
