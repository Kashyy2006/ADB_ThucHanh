"""
FitLife Hub - Lớp kết nối SQL Server, chuyển ngữ cảnh Role (EXECUTE AS USER)
và chuẩn hóa thông báo lỗi nghiệp vụ (RB / SP / RBAC).
"""
from __future__ import annotations

import datetime as dt
import random
import re
import struct
from dataclasses import dataclass
from typing import Any, List, Optional, Sequence, Tuple

import pandas as pd
import pyodbc

# Tắt connection pooling để bảo đảm mỗi kết nối đều khởi tạo sạch,
# không rò rỉ ngữ cảnh EXECUTE AS USER giữa các lượt chuyển Role.
pyodbc.pooling = False

PREFERRED_DRIVERS = (
    "ODBC Driver 18 for SQL Server",
    "ODBC Driver 17 for SQL Server",
    "ODBC Driver 13 for SQL Server",
    "SQL Server Native Client 11.0",
    "SQL Server",
)

ROLE_CONFIG = {
    "Lễ tân (rl_LeTan)": {
        "role": "rl_LeTan",
        "user": "u_test_letan",
        "short": "Lễ tân",
        "desc": "Tra cứu/đăng ký hội viên, lập hóa đơn & thanh toán, check-in/out, đặt lịch PT tại quầy.",
    },
    "Hội viên (rl_HoiVien)": {
        "role": "rl_HoiVien",
        "user": "u_test_hoivien",
        "short": "Hội viên",
        "desc": "Xem hồ sơ (CCCD đã che), gói còn hạn, lịch PT, lịch sử tập; đặt/hủy lịch PT & đánh giá HLV.",
    },
    "Huấn luyện viên (rl_HLV)": {
        "role": "rl_HLV",
        "user": "u_test_hlv",
        "short": "HLV",
        "desc": "Xem lịch dạy PT (ẩn CCCD/hóa đơn hội viên), xem đánh giá cá nhân, xác nhận trạng thái buổi tập.",
    },
    "Quản lý (rl_QuanLy)": {
        "role": "rl_QuanLy",
        "user": "u_test_quanly",
        "short": "Quản lý",
        "desc": "Báo cáo doanh thu (Extract Table), tỷ lệ lấp đầy, hiệu suất HLV, hoa hồng, chăm sóc HV & kiểm kê tồn.",
    },
}

ALLOWED_IMPERSONATION_USERS = {cfg["user"] for cfg in ROLE_CONFIG.values()}


@dataclass
class DBConfig:
    server: str = r".\SQLEXPRESS"
    database: str = "FitLife_TV2_W3Log"
    driver: str = ""
    trusted_connection: bool = True
    username: str = ""
    password: str = ""


@dataclass
class FriendlySQLError:
    category: str
    code: Optional[int]
    title: str
    message: str
    raw: str


class FitLifeDBError(Exception):
    def __init__(self, friendly: FriendlySQLError):
        super().__init__(friendly.message)
        self.friendly = friendly


def detect_odbc_driver() -> str:
    installed = pyodbc.drivers()
    for drv in PREFERRED_DRIVERS:
        if drv in installed:
            return drv
    for drv in installed:
        if "SQL Server" in drv:
            return drv
    return "ODBC Driver 17 for SQL Server"


def build_connection_string(cfg: DBConfig) -> str:
    drv = cfg.driver.strip() or detect_odbc_driver()
    parts = [
        f"DRIVER={{{drv}}}",
        f"SERVER={cfg.server.strip()}",
        f"DATABASE={cfg.database.strip()}",
        "APP=FitLifeHub_W5_Demo",
    ]
    if cfg.trusted_connection:
        parts.append("Trusted_Connection=yes")
    else:
        parts.append(f"UID={cfg.username}")
        parts.append(f"PWD={cfg.password}")

    if "Driver 18" in drv:
        parts.append("Encrypt=yes")
        parts.append("TrustServerCertificate=yes")
    elif "Driver 17" in drv or "Driver 13" in drv:
        parts.append("TrustServerCertificate=yes")
    return ";".join(parts) + ";"


def _handle_datetimeoffset(dto_value: bytes) -> str:
    """Giải mã kiểu datetimeoffset (ODBC type -155) thành chuỗi ISO dễ đọc."""
    year, month, day, hour, minute, second, frac_ns, tz_h, tz_m = struct.unpack(
        "<6hI2h", dto_value
    )
    sign = "+" if (tz_h > 0 or (tz_h == 0 and tz_m >= 0)) else "-"
    tz_str = f"{sign}{abs(tz_h):02d}:{abs(tz_m):02d}"
    return f"{year:04d}-{month:02d}-{day:02d} {hour:02d}:{minute:02d}:{second:02d} {tz_str}"


def parse_sql_error(exc: Exception) -> FriendlySQLError:
    raw = str(exc)

    # Trích mã lỗi SQL Server dạng (51409) hoặc [SQL Server]...
    code: Optional[int] = None
    m_code = re.search(r"\((\d{3,6})\)\s*\(SQL", raw)
    if not m_code:
        m_code = re.search(r"Msg\s+(\d+)", raw, re.I)
    if m_code:
        code = int(m_code.group(1))

    # Trích nội dung thông báo sạch từ driver ODBC
    clean_msg = raw
    m_msg = re.search(r"\[SQL Server\](.+?)(?:\s*\(\d+\)\s*\(SQL|$)", raw, re.S)
    if m_msg:
        clean_msg = m_msg.group(1).strip()

    # 1. Lỗi phân quyền RBAC (Msg 229 / 230)
    if code in (229, 230) or "permission was denied" in raw.lower():
        m_obj = re.search(
            r"The\s+(\w+)\s+permission was denied on the object\s+'([^']+)'",
            clean_msg,
            re.I,
        )
        if m_obj:
            action, obj_name = m_obj.group(1), m_obj.group(2)
            detail = (
                f"Vai trò hiện tại bị từ chối quyền **{action}** trên đối tượng `{obj_name}` "
                f"(theo cơ chế Least Privilege ở Step 4)."
            )
        else:
            detail = clean_msg
        return FriendlySQLError(
            category="RBAC",
            code=code or 229,
            title="Từ chối truy cập – Sai phân quyền (Msg 229)",
            message=detail,
            raw=raw,
        )

    # 2. Lỗi ràng buộc nghiệp vụ RB do TV1 cài (51000..51299)
    if code is not None and 51000 <= code <= 51299:
        return FriendlySQLError(
            category="RB",
            code=code,
            title=f"Vi phạm ràng buộc nghiệp vụ (Mã lỗi {code})",
            message=clean_msg,
            raw=raw,
        )

    # 3. Lỗi thủ tục giao tác TV2 (51400..51499)
    if code is not None and 51400 <= code <= 51499:
        title_map = {
            51400: "Xung đột khóa ghi đồng thời",
            51402: "Dữ liệu hồ sơ hội viên không hợp lệ",
            51403: "Trùng CCCD hoặc mã hội viên",
            51404: "Dữ liệu lập hóa đơn không hợp lệ",
            51405: "Trùng mã hóa đơn với yêu cầu khác",
            51406: "Thông tin xác nhận thanh toán không hợp lệ",
            51407: "Khung giờ hoặc mã lịch PT không hợp lệ",
            51408: "Gói PT không hợp lệ / hết buổi / ngoài hạn",
            51409: "Trùng lịch PT của HLV hoặc hội viên",
            51410: "Không thể chuyển trạng thái lịch PT",
            51411: "Thông tin check-in không hợp lệ",
            51412: "Hội viên đang có lượt check-in mở",
            51413: "Không có quyền vào tập hợp lệ",
            51414: "Không thể thực hiện check-out",
            51415: "Bộ lọc báo cáo doanh thu không hợp lệ",
        }
        return FriendlySQLError(
            category="SP",
            code=code,
            title=f"{title_map.get(code, 'Từ chối giao tác nghiệp vụ')} (Mã lỗi {code})",
            message=clean_msg,
            raw=raw,
        )

    # 4. Vi phạm UNIQUE / PK (2601, 2627)
    if code in (2601, 2627):
        hint = clean_msg
        if "UX_RB_CheckInMo" in raw:
            hint = "Hội viên đang có một lượt check-in mở chưa check-out (RB-21)."
        elif "UX_RB_ThuThanhCong" in raw:
            hint = "Hóa đơn này đã có giao dịch thanh toán thành công trước đó (RB-47/52)."
        elif "UX_ThanhToan_HinhThuc_ThamChieu" in raw:
            hint = "Mã tham chiếu thanh toán bị trùng trong cùng hình thức thanh toán (RB-52)."
        elif "DANH_GIA_PT" in raw:
            hint = "Lịch PT này đã được hội viên đánh giá trước đó (tối đa 1 đánh giá/buổi, AS-05)."
        elif "HOI_VIEN" in raw:
            hint = "Trùng khóa chính hoặc số CCCD của hội viên đã tồn tại (RB-03)."
        return FriendlySQLError(
            category="UNIQUE",
            code=code,
            title=f"Vi phạm ràng buộc duy nhất (Msg {code})",
            message=hint,
            raw=raw,
        )

    # 5. Vi phạm CHECK / FOREIGN KEY (547)
    if code == 547:
        return FriendlySQLError(
            category="CONSTRAINT",
            code=code,
            title="Vi phạm ràng buộc toàn vẹn CHECK / FOREIGN KEY (Msg 547)",
            message=f"Dữ liệu không thỏa miền giá trị hoặc mã tham chiếu không tồn tại. Chi tiết: {clean_msg}",
            raw=raw,
        )

    # 6. Deadlock (1205)
    if code == 1205:
        return FriendlySQLError(
            category="CONCURRENCY",
            code=code,
            title="Xung đột giao dịch đồng thời – Deadlock (Msg 1205)",
            message="SQL Server chọn phiên này làm deadlock victim để bảo toàn tính nhất quán. Hãy nhấn thử lại với cùng mã yêu cầu.",
            raw=raw,
        )

    # 7. Lỗi kết nối hoặc lỗi hệ thống khác
    return FriendlySQLError(
        category="SYSTEM",
        code=code,
        title="Lỗi thực thi SQL Server",
        message=clean_msg,
        raw=raw,
    )


def generate_bigint_id() -> int:
    """Sinh mã bigint 14 chữ số (an toàn với JS/Streamlit & không dùng MAX+1)."""
    ts = int(dt.datetime.now().strftime("%y%m%d%H%M%S"))
    return ts * 100 + random.randint(10, 99)


def _open_connection(cfg: DBConfig) -> pyodbc.Connection:
    conn = pyodbc.connect(build_connection_string(cfg), autocommit=True, timeout=10)
    conn.add_output_converter(-155, _handle_datetimeoffset)
    return conn


def test_connection(cfg: DBConfig) -> Tuple[bool, str]:
    try:
        conn = _open_connection(cfg)
        try:
            cur = conn.cursor()
            cur.execute(
                "SELECT @@SERVERNAME, DB_NAME(), CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(50));"
            )
            row = cur.fetchone()
            cur.execute(
                "SELECT COUNT(*) FROM sys.views WHERE name LIKE 'v_UV_%';"
            )
            view_cnt = cur.fetchone()[0]
            if view_cnt < 20:
                return (
                    False,
                    f"Kết nối được tới {row[1]} nhưng mới có {view_cnt}/20 User Views. "
                    "Hãy chạy 07_views_security.sql trước.",
                )
            return (
                True,
                f"Đã kết nối: {row[0]} / DB `{row[1]}` (SQL Server {row[2]}) – Sẵn sàng {view_cnt} User Views.",
            )
        finally:
            conn.close()
    except Exception as exc:
        err = parse_sql_error(exc)
        return False, f"{err.title}: {err.message}"


def _impersonate(cur: pyodbc.Cursor, as_user: Optional[str]) -> None:
    if not as_user:
        return
    if as_user not in ALLOWED_IMPERSONATION_USERS:
        raise ValueError(f"User không hợp lệ: {as_user}")
    cur.execute(f"EXECUTE AS USER = N'{as_user}';")


def _safe_revert(cur: pyodbc.Cursor, as_user: Optional[str]) -> None:
    if not as_user:
        return
    try:
        cur.execute("REVERT;")
    except Exception:
        pass


def query_df(
    cfg: DBConfig,
    sql: str,
    params: Sequence[Any] = (),
    as_user: Optional[str] = None,
) -> pd.DataFrame:
    """Thực thi câu lệnh SELECT (thường là User View) dưới đúng ngữ cảnh User/Role."""
    conn = _open_connection(cfg)
    cur = conn.cursor()
    try:
        _impersonate(cur, as_user)
        cur.execute(sql, list(params))
        if cur.description is None:
            return pd.DataFrame()
        cols = [c[0] for c in cur.description]
        rows = cur.fetchall()
        return pd.DataFrame.from_records(rows, columns=cols)
    except Exception as exc:
        raise FitLifeDBError(parse_sql_error(exc)) from exc
    finally:
        _safe_revert(cur, as_user)
        cur.close()
        conn.close()


def exec_proc_multi(
    cfg: DBConfig,
    sql: str,
    params: Sequence[Any] = (),
    as_user: Optional[str] = None,
) -> List[pd.DataFrame]:
    """Gọi Stored Procedure (hỗ trợ nhiều result sets như usp_TV2_TraCuuHoiVien)."""
    conn = _open_connection(cfg)
    cur = conn.cursor()
    results: List[pd.DataFrame] = []
    try:
        _impersonate(cur, as_user)
        cur.execute(sql, list(params))
        while True:
            if cur.description is not None:
                cols = [c[0] for c in cur.description]
                rows = cur.fetchall()
                results.append(pd.DataFrame.from_records(rows, columns=cols))
            if not cur.nextset():
                break
        return results
    except Exception as exc:
        raise FitLifeDBError(parse_sql_error(exc)) from exc
    finally:
        _safe_revert(cur, as_user)
        cur.close()
        conn.close()


def exec_sql_probe(
    cfg: DBConfig,
    sql: str,
    as_user: str,
    rollback_after: bool = True,
) -> Tuple[bool, str]:
    """
    Chạy câu lệnh kiểm thử phân quyền (RBAC Live Demo).
    Nếu rollback_after=True, bọc trong BEGIN TRAN ... ROLLBACK để không làm thay đổi dữ liệu.
    """
    conn = _open_connection(cfg)
    cur = conn.cursor()
    try:
        if rollback_after:
            cur.execute("BEGIN TRAN;")
        _impersonate(cur, as_user)
        cur.execute(sql)
        info = "Thực thi thành công (ALLOW)."
        if cur.description is not None:
            rows = cur.fetchall()
            info = f"ALLOW – Đọc thành công {len(rows)} dòng."
        return True, info
    except Exception as exc:
        err = parse_sql_error(exc)
        return False, f"[{err.title}] {err.message}"
    finally:
        _safe_revert(cur, as_user)
        if rollback_after:
            try:
                cur.execute("IF @@TRANCOUNT > 0 ROLLBACK;")
            except Exception:
                pass
        cur.close()
        conn.close()
