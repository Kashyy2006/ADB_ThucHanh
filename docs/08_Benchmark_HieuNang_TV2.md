# Phần F: Sinh dữ liệu đa quy mô và Thực nghiệm đo, đánh giá hiệu năng (Step 6 – Monitor & Tune)

**Đồ án thực hành Cơ sở dữ liệu nâng cao – Nhóm 02 (FitLife Hub) | Nhiệm vụ W4 (TV2 thực hiện)**

Tài liệu này trình bày quy trình thực nghiệm, số liệu đo đạc và đánh giá hiệu năng cho hệ quản trị cơ sở dữ liệu FitLife Hub theo **Step 6 (Monitor and Tune the Operational System)** trong khung thiết kế vật lý Chapter 07. Toàn bộ kịch bản đo được chuẩn hóa trong `08_benchmark.sql`, tự động hóa tái lập bằng `tools/run_benchmark_w4.ps1`, kèm bộ dữ liệu thô, bảng tổng hợp, nhật ký I/O và các tệp Actual Execution Plan (`.sqlplan`) lưu tại thư mục `results/benchmark/`.

---

## 1. Môi trường thực nghiệm và phương pháp đo

### 1.1. Môi trường chuẩn

Tất cả các lượt nạp dữ liệu và đo đạc trên cả 3 quy mô (`SMALL`, `MEDIUM`, `LARGE`) cùng 3 phương án (`PA0`, `PA1`, `PA2`) đều chạy trên cùng một máy chủ và cùng phiên bản SQL Server:

| Thành phần | Thông số thực tế |
| --- | --- |
| Hệ quản trị CSDL | Microsoft SQL Server 2025 (RTM) – 17.0.1000.7 (X64), Enterprise Evaluation Edition |
| Hệ điều hành | Windows 10 Home Single Language (64-bit, Build 19045) |
| Phần cứng cấp phát | 16 vCPU logic, 16.051 MB RAM |
| Bộ dữ liệu chuẩn | `03_seed.sql` với `@Seed = 20602` (xác định hoàn toàn, đối chiếu `SHA256` từng bảng) |
| Chế độ đo | Warm buffer cache (không dùng `DBCC DROPCLEANBUFFERS`); 1 lượt warm-up + 3 lượt đo chính thức |
| Cách ly dữ liệu | Mỗi giao tác chạy trong `BEGIN TRAN ... ROLLBACK` với fixture riêng (`MaHV = 900000001`, `MaHD = 900000001`); hậu kiểm 6 thủ tục `usp_RB_Kiem*` và đối chiếu đủ 27 bảng sau mỗi phương án |
| Thu thập Execution Plan | Tách riêng 1 lượt chạy `SET STATISTICS XML ON` độc lập khỏi 3 lượt đo thời gian nhằm tránh chi phí serialize XML làm sai lệch `WorkloadMs` |

> **Lưu ý hiệu chuẩn giao tác đa quy mô:** Trong `03_seed.sql`, các buổi PT tương lai được sinh rải từ ngày `2025-12-16` đến `2025-12-27`. Để giao tác `T05` (Đặt lịch PT cho HLV `101`) không gặp trùng lịch (vi phạm `RB-13`) khi mở rộng lên `MEDIUM`/`LARGE`, `08_benchmark.sql` đặt khung giờ kiểm thử sang `2025-12-29 08:00–09:00 (+07:00)`. Với `T01`, câu lệnh tra mã `CCCD` của `MaHV = 1` được đặt ngoài vùng `SET STATISTICS IO ON` để chỉ đo thuần thủ tục `usp_TV2_TraCuuHoiVien`.

### 1.2. Ba phương án so sánh (PA0, PA1, PA2)

Để tách bạch hiệu quả của từng kỹ thuật tối ưu vật lý đã thiết kế ở Phần D (`06_optimization.sql`), thực nghiệm triển khai 3 cấu hình nối tiếp trên cùng cơ sở dữ liệu cô lập cho từng quy mô:

1. **PA0 (Baseline – ban đầu):** Cài đặt `01_schema.sql` → `02_constraints .sql` → `03_seed.sql` → `04_procedures.sql`. Chỉ có 27 Clustered Primary Key và 6 Nonclustered Index gốc từ ràng buộc `UNIQUE` / Filtered `UNIQUE`.
2. **PA1 (Tối ưu Index – Step 2.3 Phần 1):** Áp dụng bổ sung 10 Nonclustered Index từ Phần 1 của `06_optimization.sql` (nâng tổng số Nonclustered Index từ 6 lên 16), chưa thay đổi trigger và chưa tạo bảng tổng hợp. Phương án này cô lập trực tiếp tác động đọc/ghi và chi phí dung lượng của hệ thống chỉ mục.
3. **PA2 (Tối ưu hoàn chỉnh – Full `06_optimization.sql`):** Áp dụng trọn bộ `06_optimization.sql`, gồm 10 Nonclustered Index + thu hẹp phạm vi kiểm tra của các trigger nóng (`usp_RB_KiemHoaDon @MaHD`, `TR_RB_HOA_DON`, `TR_RB_CHI_TIET_HOA_DON`, `TR_RB_GIAO_DICH_THANH_TOAN`, `TR_RB_LUOT_CHECK_IN`) + tạo bảng tổng hợp doanh thu tháng `TK_DOANH_THU_THANG` và thủ tục làm mới `usp_TV2_CapNhatDoanhThuThang` (Step 5.6). *(Ghi chú: PA2 tương ứng với phiên bản tối ưu hoàn chỉnh đã kiểm thử sơ bộ trên `SMALL` ở cuối Phần D.)*

---

## 2. Kết quả nạp và xác thực dữ liệu đa quy mô

File `03_seed.sql` được chạy từ cơ sở dữ liệu trống ở cả 3 mức `SMALL`, `MEDIUM` và `LARGE` với cùng `@Seed = 20602`. Toàn bộ 27 bảng ở cả 3 quy mô đều đạt `ChenhLech = 0`, vượt qua 6 thủ tục kiểm tra ràng buộc nghiệp vụ trước `COMMIT` và sinh đủ mã băm `SHA256` (lưu chi tiết tại `results/benchmark/w4_seed_verification.csv`).

| Quy mô | Số hội viên | Số hóa đơn | Số chi tiết HĐ | Số lượt check-in | Tổng dòng (27 bảng) | Hệ số quy mô | Thời gian seed | Sai lệch |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **SMALL** | 120 | 240 | 304 | 840 | **4.157** | 1,00× | 4,29 s | 0 |
| **MEDIUM** | 600 | 1.200 | 1.520 | 4.200 | **17.615** | 4,24× | 28,25 s | 0 |
| **LARGE** | 2.400 | 4.800 | 6.080 | 16.800 | **68.077** | 16,38× | 170,24 s | 0 |

Nhận xét: Thời gian nạp dữ liệu tăng nhanh hơn tuyến tính (`4,29s` → `28,25s` → `170,24s`, tăng `39,7×` khi tổng dòng tăng `16,4×`) vì trong quá trình seed trên nền PA0, toàn bộ 18 trigger ràng buộc nghiệp vụ đều bật để bảo đảm tính hợp lệ tuyệt đối của bộ dữ liệu thử nghiệm.

---

## 3. So sánh hiệu năng tổng thể và khả năng mở rộng (Scaling)

Bảng dưới tổng hợp tổng số **Logical Reads** (trang 8 KB) và tổng **Response Time** (`WorkloadMs`) của cả 8 giao tác chuẩn `T01–T08` (trung bình 3 lượt đo sau warm-up) trên 3 quy mô:

| Quy mô | Phương án | Tổng Logical Reads (T01–T08) | Giảm I/O vs PA0 | Tổng Response Time (ms) | Giảm thời gian vs PA0 | Hệ số tăng tốc |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| **SMALL** (4.157 dòng) | PA0 | 119.444,0 | — | 1.501,48 | — | 1,00× |
| | PA1 | 103.741,0 | -13,1% | 564,59 | -62,4% | 2,66× |
| | **PA2** | **52.475,0** | **-56,1%** | **311,75** | **-79,2%** | **4,82×** |
| **MEDIUM** (17.615 dòng) | PA0 | 735.713,6 | — | 12.187,40 | — | 1,00× |
| | PA1 | 491.386,3 | -33,2% | 2.785,76 | -77,1% | 4,37× |
| | **PA2** | **257.514,0** | **-65,0%** | **1.925,67** | **-84,2%** | **6,33×** |
| **LARGE** (68.077 dòng) | PA0 | 4.700.265,7 | — | 50.973,31 | — | 1,00× |
| | PA1 | 2.291.528,6 | -51,2% | 8.119,99 | -84,1% | 6,28× |
| | **PA2** | **1.185.889,0** | **-74,8%** | **4.761,86** | **-90,7%** | **10,70×** |

![So sánh tổng Logical Reads và thời gian phản hồi PA0-PA1-PA2 trên 3 quy mô](diagrams/w4_total_io_scaling.png)

### Phân tích quy luật mở rộng (Scaling)

1. **Hiệu ứng suy giảm phi tuyến ở PA0:** Khi tổng số dòng tăng `16,38×` từ `SMALL` lên `LARGE`, tổng Logical Reads của PA0 phình tới **`39,35×`** (từ `119,4 nghìn` lên `4,70 triệu` trang 8 KB, tương đương ~35,9 GB đọc logic trong RAM cho đúng 1 vòng 8 giao tác) và tổng thời gian chạy tăng **`33,95×`** (từ `1,50s` lên `50,97s`). Nguyên nhân là các phép nối qua khóa ngoại không có index và các trigger quét toàn bảng tạo độ phức tạp xấp xỉ $O(N^2)$.
2. **Hiệu quả tối ưu ngày càng rõ khi dữ liệu lớn:** Mức cắt giảm I/O của PA1 tăng từ `-13,1%` (`SMALL`) → `-33,2%` (`MEDIUM`) → **`-51,2%`** (`LARGE`). Kết hợp thêm tối ưu phạm vi trigger ở PA2, mức giảm I/O mở rộng từ `-56,1%` → `-65,0%` → **`-74,8%`**, còn tổng thời gian phản hồi giảm **`-90,7%`** (từ `50,97s` xuống `4,76s`, nhanh hơn **`10,70×`**).
3. **Tính bổ trợ giữa PA1 và PA2:** Ở tập `LARGE`, riêng 10 Nonclustered Index (PA1) đã loại bỏ được hơn một nửa lượng trang đọc (`-2,41 triệu` reads, giảm `84,1%` thời gian); sau đó tối ưu trigger (PA2) tiếp tục cắt thêm `1,11 triệu` reads (tổng cộng giảm `3,51 triệu` reads) và giải quyết triệt để độ trễ ở lập hóa đơn (`T03`), thanh toán (`T04`), check-in (`T06`) và check-out (`T07`).

---

## 4. Phân tích chi tiết từng giao tác (T01–T08) và Extract Table

### 4.1. Bảng kết quả chi tiết trên tập LARGE (68.077 dòng)

| Giao tác | Loại | PA0 Reads | PA1 Reads | PA2 Reads | Giảm I/O (PA2/PA0) | PA0 Time (ms) | PA1 Time (ms) | PA2 Time (ms) | Giảm Time (PA2/PA0) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **T01** – Tra cứu hội viên | READ | 201,0 | 32,0 | **32,0** | **-84,1%** | 8,88 | 1,33 | **1,32** | **-85,1%** |
| **T02** – Đăng ký hội viên | WRITE | 23.115,0 | 23.115,0 | 23.115,0 | 0,0% | 47,50 | 57,23 | 58,11 | **+22,3%** |
| **T03** – Lập hóa đơn | WRITE | 326.259,0 | 268.979,0 | **48.281,7** | **-85,2%** | 3.855,84 | 450,49 | **114,52** | **-97,0%** |
| **T04** – Xác nhận thanh toán | WRITE | 1.234.152,7 | 665.430,0 | **444.742,0** | **-64,0%** | 15.271,02 | 1.951,79 | **1.587,85** | **-89,6%** |
| **T05** – Đặt lịch PT | WRITE | 783.114,0 | 337.406,3 | **337.406,3** | **-56,9%** | 7.715,89 | 1.346,39 | **1.530,82** | **-80,2%** |
| **T06** – Check-in tự do | WRITE | 1.555.538,0 | 664.307,3 | **332.185,0** | **-78,6%** | 15.659,66 | 2.944,64 | **1.457,56** | **-90,7%** |
| **T07** – Check-out | WRITE | 777.705,0 | 332.146,0 | **14,0** | **-99,998%** | 8.405,52 | 1.360,78 | **1,68** | **-99,98%** |
| **T08** – Doanh thu trực tiếp | READ | 181,0 | 113,0 | **113,0** | **-37,6%** | 9,00 | 7,34 | 10,00 | +11,1% |
| **Tổng cộng (T01–T08)** | — | **4.700.265,7** | **2.291.528,6** | **1.185.889,0** | **-74,8%** | **50.973,31** | **8.119,99** | **4.761,86** | **-90,7%** |
| *T08b – Extract `TK_DOANH_THU_THANG`* | *READ (PA2)* | *181,0 (T08)* | *—* | ***2,0*** | ***-98,9%*** | *9,00 (T08)* | *—* | ***1,00*** | ***-88,9%*** |
| *W_REFRESH – Làm mới Extract Table* | *BATCH (PA2)* | *—* | *—* | *365,0* | *—* | *—* | *—* | *17,33* | *—* |

### 4.2. Bảng đối chiếu nhanh trên tập SMALL và MEDIUM

| Giao tác | SMALL PA0 → PA1 → PA2 (Reads) | SMALL PA0 → PA2 (ms) | MEDIUM PA0 → PA1 → PA2 (Reads) | MEDIUM PA0 → PA2 (ms) |
| --- | --- | --- | --- | --- |
| **T01** | 32 → 30 → 30 (-6,3%) | 2,67 → 12,33* | 70 → 32 → 32 (-54,3%) | 7,67 → 1,33 (-82,7%) |
| **T02** | 1.935 → 1.935 → 1.935 (0,0%) | 7,67 → 8,00 (+4,3%) | 6.704 → 6.704 → 6.704 (0,0%) | 20,97 → 24,85 (+18,5%) |
| **T03** | 17.349 → 17.029 → 3.697 (-78,7%) | 210,00 → 67,82 (-67,7%) | 80.918 → 73.262 → 18.820 (-76,7%) | 847,42 → 545,36 (-35,6%) |
| **T04** | 38.150 → 34.637 → 21.302 (-44,2%) | 520,27 → 150,60 (-71,1%) | 216.757 → 159.620 → 105.189 (-51,5%) | 3.776,36 → 1.052,25 (-72,1%) |
| **T05** | 15.950 → 12.983 → 12.983 (-18,6%) | 163,02 → 39,33 (-75,9%) | 109.043 → 64.148 → 64.155 (-41,2%) | 1.860,49 → 152,11 (-91,8%) |
| **T06** | 30.598 → 24.661 → 12.366 (-59,6%) | 384,18 → 29,67 (-92,3%) | 214.795 → 125.067 → 62.564 (-70,9%) | 3.743,18 → 145,10 (-96,1%) |
| **T07** | 15.284 → 12.323 → 19 (-99,9%) | 212,67 → 3,00 (-98,6%) | 107.375 → 62.517 → 14 (-99,99%) | 1.927,30 → 1,34 (-99,93%) |
| **T08** | 146 → 143 → 143 (-2,1%) | 1,00 → 1,00 (0,0%) | 51 → 36 → 36 (-29,4%) | 4,01 → 3,33 (-17,0%) |
| **T08b** | — → — → **2** (-98,6% vs T08) | — → **1,00** | — → — → **2** (-96,1% vs T08) | — → **0,98** |

*\*Ghi chú: Ở `SMALL`, `T01` và `T08` đều dưới ~12 ms nên sai khác vài mili-giây chịu nhiễu lập lịch CPU của Windows; chỉ số `Logical Reads` ổn định tuyệt đối giữa các lượt chạy và phản ánh chính xác chi phí I/O.*

![So sánh Logical Reads từng giao tác trên tập LARGE](diagrams/w4_large_io_by_tx.png)

![So sánh thời gian phản hồi từng giao tác trên tập LARGE](diagrams/w4_large_latency_by_tx.png)

### 4.3. Nhận xét chuyên sâu về mức cải thiện và chi phí ghi bổ sung

- **Tra cứu quầy lễ tân (`T01`):** Nhờ bộ index trên khóa ngoại (`IX_HOA_DON_MaHV`, `IX_GOI_DA_MUA_HoaDon`, `IX_LICH_PT_MaGoiMua`, `IX_CHECK_IN_TU_DO_MaGoiMua`, `IX_SU_DUNG_DV_MaGoiMua`), số logical reads của `T01` gần như **hằng số $O(\log N)$** dù dữ liệu tăng `16,4×`: `30` reads (SMALL) → `32` reads (MEDIUM) → `32` reads (LARGE), giảm `-84,1%` so với PA0 trên LARGE (`201` reads) và duy trì phản hồi `1,3 ms`.
- **Chi phí ghi bổ sung (Write Overhead) thể hiện rõ trên `T02`:** `T02` (`usp_TV2_DangKyHoiVien`) chỉ chèn mới 1 dòng vào `HOI_VIEN` và `LICH_SU_HANG` rồi kích hoạt trigger `TR_RB_LICH_SU_HANG` (gọi `fn_RB_Hang` quét toàn bộ hóa đơn). Các index mới không giúp giảm đọc cho `T02` (`23.115` reads không đổi trên LARGE), nhưng làm thời gian thực thi tăng từ `47,50 ms` (PA0) lên `57,23 ms` (PA1) và `58,11 ms` (PA2, **`+22,3%`**) do chi phí kiểm tra/bảo trì cây chỉ mục và biên dịch kế hoạch với số lượng chỉ mục nhiều hơn. Đây là mức đánh đổi nhỏ (`+10,6 ms`) và hoàn toàn chấp nhận được so với `46,2 giây` tiết kiệm được ở các giao tác còn lại.
- **Lập hóa đơn (`T03`) và Xác nhận thanh toán (`T04`):** Ở PA1, chỉ mục giảm `17,6%` I/O cho `T03` và `46,1%` I/O cho `T04`. Khi bổ sung thu hẹp phạm vi `usp_RB_KiemHoaDon @MaHD` ở PA2 (tránh chạy `v_RB_PhanBo` trên toàn bộ 4.800 hóa đơn khi chỉ thao tác 1 mã), `T03` giảm mạnh **`-85,2%`** I/O (`326k → 48k` reads) và **`-97,0%`** độ trễ (`3,86s → 114,5 ms`, nhanh hơn **`33,7×`**); `T04` giảm **`-64,0%`** I/O và **`-89,6%`** độ trễ (`15,27s → 1,59s`, nhanh hơn **`9,6×`**).
- **Đặt lịch PT (`T05`), Check-in (`T06`) và Check-out (`T07`):** Trên tập LARGE, riêng 10 chỉ mục ở PA1 đã cắt ngay **`~57%`** I/O trên cả ba giao tác (`T05`: `-56,9%`, `T06`: `-57,3%`, `T07`: `-57,3%`) nhờ loại bỏ scan trên `CHECK_IN_TU_DO` (14.800 dòng), `CHECK_IN_PT`, `LICH_PT` và `GOI_DA_MUA`. Sang PA2, việc bỏ qua lời gọi `usp_RB_KiemQuyen` dư thừa trong `TR_RB_LUOT_CHECK_IN` khi mới insert dòng cha hoặc khi check-out chỉ cập nhật `GioRa` giúp:
  - `T06` (Check-in) giảm tổng cộng **`-78,6%`** I/O (`1,56 triệu → 332k` reads) và **`-90,7%`** độ trễ (`15,66s → 1,46s`).
  - `T07` (Check-out) giảm gần như tuyệt đối từ `777.705` xuống **`14` logical reads (`-99,998%`)**, thời gian phản hồi từ **`8.405,5 ms` xuống `1,68 ms` (nhanh hơn `5.003×`)**.
- **Đánh đổi bảng tổng hợp doanh thu (`T08` vs `T08b` & `W_REFRESH` – Step 5.6):** Trên tập LARGE, truy vấn báo cáo doanh thu trực tiếp `T08` giảm từ `181` xuống `113` reads (`-37,6%`) nhờ `IX_HOA_DON_DoanhThu`. Khi chuyển sang đọc bảng tổng hợp `TK_DOANH_THU_THANG` (`T08b`, đồng thời là bảng nền cho view `v_UV_QuanLy_DoanhThuThang` của W3), chi phí đọc giảm chỉ còn **`2` logical reads (`-98,9%`) và `1,0 ms`**, bất biến theo quy mô dữ liệu (`2` reads trên cả SMALL, MEDIUM, LARGE). Chi phí chạy thủ tục làm mới định kỳ `W_REFRESH` (`usp_TV2_CapNhatDoanhThuThang`) trên LARGE chỉ tốn **`365` reads (`17,33 ms`)** — nghĩa là chỉ cần **4 lượt xem báo cáo** trong một chu kỳ làm mới là đã hòa vốn I/O so với truy vấn trực tiếp!

---

## 5. Đánh giá dung lượng lưu trữ (Disk Storage)

Dung lượng thực tế được thu thập từ `sys.dm_db_partition_stats` trên toàn bộ 27 bảng nghiệp vụ (và bảng thứ 28 `TK_DOANH_THU_THANG` ở PA2), lưu chi tiết theo từng bảng tại `results/benchmark/w4_storage.csv`:

| Quy mô | Phương án | Số bảng | Tổng NCI | Data (KB) | Index (KB) | Unused (KB) | Reserved (KB) | Index / Data | Tăng Index (KB) | Tăng Reserved (KB) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **SMALL** | PA0 | 27 | 6 | 632 | 112 | 2.016 | 2.760 | 17,7% | — | — |
| | PA1 | 27 | 16 | 632 | 400 | 3.088 | 4.120 | 63,3% | +288 | +1.360 |
| | PA2 | 28 | 16 | 648 | 416 | 3.128 | 4.192 | 64,2% | +304 | +1.432 |
| **MEDIUM** | PA0 | 27 | 6 | 1.512 | 232 | 2.168 | 3.912 | 15,3% | — | — |
| | PA1 | 27 | 16 | 1.512 | 1.032 | 3.432 | 5.976 | 68,3% | +800 | +2.064 |
| | PA2 | 28 | 16 | 1.528 | 1.064 | 3.456 | 6.048 | 69,6% | +832 | +2.136 |
| **LARGE** | PA0 | 27 | 6 | 4.640 | 584 | 2.336 | 7.560 | 12,6% | — | — |
| | PA1 | 27 | 16 | 4.640 | 3.208 | 3.440 | 11.288 | 69,1% | +2.624 | +3.728 |
| | PA2 | 28 | 16 | 4.656 | 3.240 | 3.464 | 11.360 | 69,6% | +2.656 | +3.800 |

![Phân tích dung lượng lưu trữ Data vs Index trên 3 quy mô và Top 8 bảng lớn nhất](diagrams/w4_storage_overhead.png)

### Phân tích chi phí không gian lưu trữ

1. **Chi phí của 10 Nonclustered Index (PA1):** Trên tập `LARGE` (68.077 dòng), `DataKB` giữ nguyên `4.640 KB` (`4,53 MB`), trong khi `IndexKB` tăng từ `584 KB` lên `3.208 KB` (**`+2.624 KB` ≈ `2,56 MB`**), đưa tỷ lệ `Index/Data` từ `12,6%` lên `69,1%` — hoàn toàn nằm trong ngưỡng tiêu chuẩn (`50%–100%`) của hệ thống OLTP có chỉ mục phủ (covering index với cột `INCLUDE`).
2. **Bảng chiếm dung lượng cao nhất trên LARGE PA2:**
   - `LUOT_CHECK_IN` (16.800 dòng, 2 NCI): `1.104 KB` Data + `808 KB` Index (`2.136 KB` Reserved).
   - `GIAO_DICH_THANH_TOAN` (5.203 dòng, 3 NCI): `496 KB` Data + `704 KB` Index (`1.568 KB` Reserved).
   - `HOA_DON` (4.800 dòng, 2 NCI): `488 KB` Data + `704 KB` Index (`1.560 KB` Reserved).
   - `CHECK_IN_TU_DO` (14.800 dòng, 1 NCI): `384 KB` Data + `344 KB` Index (`976 KB` Reserved).
3. **Chi phí của Extract Table `TK_DOANH_THU_THANG` (PA2):** Bảng tổng hợp chỉ có 120 dòng (12 chi nhánh × 10 tháng hoạt động có hóa đơn thanh toán) trên `LARGE`, chiếm đúng **`16 KB` Data + `32 KB` Index (`72 KB` Reserved)** — nhỏ hơn `0,65%` tổng dung lượng CSDL nhưng giúp cắt `98,9%` I/O cho báo cáo doanh thu.
4. **Tổng kết đánh đổi dung lượng:** Đầu tư thêm **`3,71 MB`** không gian đĩa (`7,38 MB → 11,09 MB` Reserved trên `LARGE`) để tiết kiệm `3,51 triệu` trang đọc logic và rút thời gian xử lý tổng từ `51,0s` xuống `4,8s` là sự đánh đổi cực kỳ hiệu quả.

---

## 6. Phân tích Actual Execution Plan và lộ trình tối ưu tiếp theo

Tất cả kế hoạch thực thi thực tế tiêu biểu trên `LARGE` (câu lệnh có `StatementSubTreeCost` cao nhất của từng giao tác) đã được xuất thành tệp `.sqlplan` mở trực tiếp trong SSMS tại `results/benchmark/plans_large/` (bảng tổng hợp đầy đủ 3 quy mô lưu tại `results/benchmark/w4_plan_summary.csv`).

### 6.1. Chuyển dịch toán tử vật lý trên tập LARGE (PA0 → PA1 → PA2)

| Giao tác | PA0 (Stmts / Scan / Seek / TopCost) | PA1 (Stmts / Scan / Seek / TopCost) | PA2 (Stmts / Scan / Seek / TopCost) | Tệp `.sqlplan` (LARGE) |
| --- | --- | --- | --- | --- |
| **T01** | 2 / **5 Scan** / 7 Seek / `0,2837` | 2 / **0 Scan** / 13 Seek / `0,0519` | 2 / **0 Scan** / 13 Seek / `0,0519` | `PA0_T01_top.sqlplan`, `PA2_T01_top.sqlplan` |
| **T02** | 9 / 19 Scan / 5 Seek / `9,0236` | 9 / 19 Scan / 5 Seek / `9,0236` | 9 / 19 Scan / 5 Seek / `9,0236` | `PA0_T02_top.sqlplan`, `PA2_T02_top.sqlplan` |
| **T03** | 30 / 72 Scan / 27 Seek / `0,3502` | 30 / 71 Scan / 28 Seek / `0,3503` | 32 / **65 Scan** / 34 Seek / **`0,0476`** | `PA0_T03_top.sqlplan`, `PA2_T03_top.sqlplan` |
| **T04** | 61 / 134 Scan / 81 Seek / `9,0236` | 61 / 132 Scan / 86 Seek / `9,0236` | 65 / **128 Scan** / 94 Seek / `9,0236` | `PA0_T04_top.sqlplan`, `PA2_T04_top.sqlplan` |
| **T05** | 24 / 64 Scan / 47 Seek / `0,2139` | 24 / **59 Scan** / 53 Seek / **`0,0902`** | 24 / 59 Scan / 53 Seek / `0,0902` | `PA0_T05_top.sqlplan`, `PA2_T05_top.sqlplan` |
| **T06** | 28 / 76 Scan / 81 Seek / `0,2139` | 28 / 71 Scan / 86 Seek / `0,0902` | **20** / **47 Scan** / 57 Seek / `0,0902` | `PA0_T06_top.sqlplan`, `PA2_T06_top.sqlplan` |
| **T07** | 13 / 33 Scan / 34 Seek / `0,2139` | 13 / 32 Scan / 35 Seek / `0,0902` | **4** / **3 Scan** / 4 Seek / **`0,0479`** | `PA0_T07_top.sqlplan`, `PA2_T07_top.sqlplan` |
| **T08** | 1 / 3 Scan / 0 Seek / `0,3059` | 1 / 2 Scan / 1 Seek / `0,2423` | 1 / 2 Scan / 1 Seek / `0,2423` | `PA0_T08_top.sqlplan`, `PA2_T08_top.sqlplan` |
| **Tổng (T01–T08)** | **168 stmts / 406 Scan / 282 Seek** | **168 stmts / 386 Scan / 307 Seek** | **157 stmts / 323 Scan / 261 Seek** | — |
| *T08b (PA2)* | *—* | *—* | ***1 stmt / 0 Scan / 1 Seek / `0,0035`*** | `PA2_T08b_top.sqlplan` |

![Chuyển dịch toán tử Scan sang Seek trong Execution Plan và đánh đổi Extract Table trên LARGE](diagrams/w4_plan_scans_vs_seeks.png)

### 6.2. Các điểm nghẽn còn lại phát hiện từ Actual Execution Plan (Lộ trình tối ưu pha sau)

Quá trình đọc Actual Execution Plan của PA2 trên `LARGE` cho thấy rõ **3 nút thắt gốc rễ** chiếm phần lớn trong `1,19 triệu` reads còn lại — đây là cơ sở chính xác để tối ưu sâu hơn ở giai đoạn vận hành thật:

1. **Hàm xét hạng `fn_RB_Hang(i.HieuLucTu)` trong `TR_RB_LICH_SU_HANG` (`TopCost = 9,0236` ở `T02` và `T04`):** Mỗi lần đăng ký hội viên mới (`T02`) hoặc chốt thanh toán (`T04`), trigger gọi inline TVF tính lại tổng chi tiêu 12 tháng rồi lọc `WHERE f.MaHV = i.MaHV`. Do thiếu tham số `@MaHV` đẩy trực tiếp vào bên trong thân hàm, SQL Server quét lại tập hóa đơn lớn. *Khuyến nghị:* bổ sung tham số `@MaHV bigint = NULL` vào `fn_RB_Hang` hoặc tách nhanh trường hợp hội viên mới chưa có hóa đơn.
2. **Kiểm tra chéo toàn bảng trong `usp_RB_KiemQuyen` (`T05` và `T06`, ~332k reads ở LARGE):** Trong PA2, câu lệnh đắt nhất của `T05` và `T06` là phép tự nối `LICH_PT a JOIN LICH_PT b` kiểm tra trùng giờ của toàn bộ 2.400 lịch PT và `v_RB_LuotGoi` trên toàn bộ 3.680 gói đã mua. *Khuyến nghị:* truyền `@MaGoiMua` / `@MaHV` / `@MaNVHLV` vào `usp_RB_KiemQuyen` (tương tự cách đã làm cho `usp_RB_KiemHoaDon @MaHD`) để giảm độ phức tạp từ $O(N)$ xuống $O(\log N)$.
3. **Mệnh đề lọc kép `WHERE (@MaHD IS NULL OR MaHD = @MaHD)` trong `usp_RB_KiemHoaDon` (`T03`, còn 48k reads ở LARGE):** Dù đã loại bỏ hoàn toàn phép quét `v_RB_PhanBo`, 4 câu `IF EXISTS` đầu trong `usp_RB_KiemHoaDon` dùng điều kiện `(@MaHD IS NULL OR ...)` khiến SQL Server có thể giữ kế hoạch quét thay vì Index Seek nếu kế hoạch bị biên dịch trước với `@MaHD = NULL` (hiện tượng *Parameter Sniffing*). *Khuyến nghị:* tách tường minh nhánh `IF @MaHD IS NOT NULL ... ELSE ...` hoặc gắn `OPTION (RECOMPILE)` cho 4 truy vấn kiểm tra này.

---

## 7. Kiểm chứng tích hợp toàn tuyến (`01 → 08`) và kết luận

Sau khi hoàn tất đo đạc trên tập `LARGE`, hệ thống đã chạy kiểm chứng tích hợp đầy đủ toàn bộ chuỗi script từ cơ sở dữ liệu trống:

```text
01_schema.sql → 02_constraints .sql → 03_seed.sql (LARGE, 68.077 dòng)
  → 04_procedures.sql → 06_optimization.sql → 07_views_security.sql (14/14 SEC PASS)
  → 08_benchmark.sql → Hậu kiểm 6 thủ tục RB + 27 bảng nguyên vẹn: PASS
```

### Kết luận chung của Step 6 (W4)

- Bộ giải pháp vật lý của FitLife Hub (`06_optimization.sql` – PA2) đạt hiệu quả vượt kỳ vọng ban đầu (`60%`), rút giảm **`-74,8%` Logical Reads** và **`-90,7%` tổng thời gian phản hồi** (tăng tốc **`10,7×`**) trên quy mô `LARGE` mà không thay đổi cấu trúc 27 bảng gốc và giữ nguyên 100% tính đúng đắn của toàn bộ ràng buộc nghiệp vụ.
- Tác động phụ đã được định lượng minh bạch: chi phí ghi tăng nhẹ trên giao tác chèn thuần `T02` (`+22,3%`, tức `+10,6 ms`), dung lượng cấp phát đĩa tăng `3,71 MB` (`+50,3%` Reserved KB trên `LARGE`) cho 10 chỉ mục và bảng tổng hợp doanh thu, cùng chi phí làm mới định kỳ `TK_DOANH_THU_THANG` chỉ `17,3 ms` (`365` reads).
- Toàn bộ bằng chứng thực nghiệm (`08_benchmark.sql`, `tools/run_benchmark_w4.ps1`, các tệp CSV/log/`.sqlplan` trong `results/benchmark/` và 5 biểu đồ trong `docs/diagrams/w4_*.png`) đã sẵn sàng ghép vào báo cáo tổng hợp ở bước W7.
