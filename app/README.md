# FitLife Hub – App Demo theo User Views & RBAC (Nhiệm vụ W5 – TV3)

Ứng dụng minh họa tầng giao diện người dùng (Streamlit + `pyodbc`) kết nối trực tiếp SQL Server cho hệ thống **FitLife Hub**, bám sát 20 User Views và 4 Database Role đã cài đặt ở `07_views_security.sql` cùng bộ thủ tục nghiệp vụ `usp_TV2_*` ở `04_procedures.sql`.

## 1. Cấu trúc thư mục `app/`

| File / Thư mục | Vai trò |
| :--- | :--- |
| `app/main.py` | Điểm khởi chạy Streamlit, cấu hình kết nối SQL Server và bộ chuyển đổi 4 Role (`rl_LeTan`, `rl_HoiVien`, `rl_HLV`, `rl_QuanLy`). |
| `app/db.py` | Quản lý kết nối `pyodbc` (tự nhận ODBC Driver 18/17), giải mã `datetimeoffset`, thực thi `EXECUTE AS USER ... REVERT` sạch trên từng phiên, sinh mã `bigint` và chuẩn hóa thông báo lỗi SQL Server (`Msg 229`, `510xx`, `514xx`, `2601/2627`, `547`, `1205`). |
| `app/components.py` | Thành phần UI dùng chung: định dạng VND, hiển thị lỗi thân thiện, ô sinh mã `bigint` hỗ trợ demo idempotent retry, khối kiểm thử phân quyền trực tiếp (RBAC Live Probe). |
| `app/views_letan.py` | Màn hình **Lễ tân** (`u_test_letan`): tra cứu & đăng ký HV, lập hóa đơn & xác nhận thanh toán, check-in/out, đặt & cập nhật lịch PT, tồn kho & test chặn quyền. |
| `app/views_hoivien.py` | Màn hình **Hội viên** (`u_test_hoivien`): xem hồ sơ (CCCD đã che `********1234`), gói còn lượt, tự đặt/hủy lịch PT, đánh giá HLV (`usp_DanhGiaPT`), lịch sử tập & test chặn quyền. |
| `app/views_hlv.py` | Màn hình **HLV** (`u_test_hlv`): xem lịch dạy PT (ẩn CCCD/SĐT/hóa đơn hội viên), xác nhận hoàn thành/hủy buổi tập, xem đánh giá chuẩn RB-81 & test chặn quyền. |
| `app/views_quanly.py` | Màn hình **Quản lý** (`u_test_quanly`): doanh thu tháng từ Extract Table (`TK_DOANH_THU_THANG`), doanh thu mặt hàng, tỷ lệ lấp đầy (`fn_RB_LapDay`), hiệu suất HLV, hoa hồng PT/bán hàng, chăm sóc HV, kiểm kê tồn kho & test chặn quyền. |
| `app/requirements.txt` | Danh sách thư viện Python cần cài (`streamlit`, `pyodbc`, `pandas`). |
| `app/run_app.ps1` | Script PowerShell khởi chạy nhanh ứng dụng. |
| `app/screenshots/` | Thư mục lưu bộ ảnh chụp màn hình minh chứng theo từng User View. |

## 2. Yêu cầu môi trường

1. **SQL Server** (2016 SP1+ / 2022 / 2025 Express) đã cài sạch theo thứ tự:
   `01_schema.sql` → `02_constraints .sql` → `03_seed.sql` → `04_procedures.sql` → `06_optimization.sql` → `07_views_security.sql`.
2. **ODBC Driver 17 hoặc 18 for SQL Server** trên Windows.
3. **Python 3.9+** đã cài trong `PATH`.

## 3. Hướng dẫn cài đặt và chạy

Mở **PowerShell** tại thư mục gốc repo `ADB_ThucHanh`:

```powershell
# 1. Cài thư viện lần đầu
python -m pip install -r .\app\requirements.txt

# 2. Khởi chạy ứng dụng
streamlit run .\app\main.py
```

Hoặc dùng nhanh script có sẵn:

```powershell
.\app\run_app.ps1 -InstallDeps
```

Trình duyệt sẽ tự mở tại `http://localhost:8501`. Ở thanh bên trái:
1. Kiểm tra `Server / Instance` (mặc định `.\SQLEXPRESS`) và `Database` (mặc định `FitLife_TV2_W3Log`).
2. Nhấn **Kiểm tra kết nối** để xác nhận đủ 20 User Views.
3. Chọn lần lượt 4 Role để trải nghiệm các màn hình và kiểm thử nghiệp vụ / phân quyền.

## 4. Kịch bản gợi ý chụp ảnh minh chứng & quay Video Demo (W6)

Lưu ảnh chụp vào thư mục `app/screenshots/` theo gợi ý sau:

1. `01_letan_tracuu_dangky.png`: Góc nhìn `rl_LeTan` — gọi `usp_TV2_TraCuuHoiVien` cho `CCCD = 000000000003` và đăng ký hội viên mới (kèm thử lỗi trùng CCCD để hiện cảnh báo `51403`).
2. `02_letan_hoadon_thanhtoan.png`: Lập hóa đơn (`usp_TV2_LapHoaDon`) và xác nhận thanh toán (`usp_TV2_XacNhanThanhToan`).
3. `03_letan_checkin_pt.png`: Danh sách `v_UV_LeTan_CheckInDangMo`, check-in/out và thử lỗi trùng lịch PT (`51409`).
4. `04_hoivien_hoso_danhgia.png`: Góc nhìn `rl_HoiVien` — hiển thị `CCCD_Che = ********0003`, số buổi PT còn lại và đánh giá HLV (`usp_DanhGiaPT`).
5. `05_hlv_lichday_danhgia.png`: Góc nhìn `rl_HLV` — lịch dạy ẩn hoàn toàn thông tin định danh/tài chính của hội viên và điểm đánh giá RB-81.
6. `06_quanly_dashboard.png`: Góc nhìn `rl_QuanLy` — biểu đồ doanh thu từ Extract Table `TK_DOANH_THU_THANG`, tỷ lệ lấp đầy `fn_RB_LapDay` và hiệu suất HLV.
7. `07_rbac_deny_demo.png`: Màn hình kiểm thử RBAC trực tiếp hiển thị SQL Server chặn quyền `Msg 229` khi role truy vấn bảng gốc hoặc chức năng ngoài thẩm quyền.
