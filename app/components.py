"""Thành phần giao diện kiểu hệ thống quản trị doanh nghiệp (SMAS 4.0 style)."""
from __future__ import annotations

import html
from typing import List, Sequence, Tuple

import pandas as pd
import streamlit as st

from db import DBConfig, FitLifeDBError, exec_sql_probe, generate_bigint_id


def inject_enterprise_css() -> None:
    """
    Áp dụng phong cách phần mềm quản trị thực tế (tương tự SMAS 4.0 / AdminLTE):
    - Font Segoe UI / Roboto / Arial sắc nét, cỡ chữ gọn 13.5px.
    - Thanh điều hướng trái màu tối (#222D32) với menu dọc phân cấp rõ ràng.
    - Vùng làm việc nền xám trung tính (#ECF0F5), khung chức năng phẳng bo nhẹ 3px,
      có thanh tiêu đề xám nhạt (#F4F6F9) và đường kẻ phân tách rõ.
    """
    st.markdown(
        """
        <style>
        /* Typography chuẩn phần mềm quản trị Windows/Web */
        html, body, .stApp, [class*="css"] {
            font-family: "Segoe UI", "Roboto", "Arial", "Tahoma", sans-serif !important;
        }
        code, pre {
            font-family: "Consolas", "Courier New", monospace !important;
        }

        /* Ẩn khoảng thừa đầu trang & đặt nền xám công sở */
        .stApp {
            background-color: #ECF0F5;
            color: #1F2937;
            font-size: 13.5px;
        }
        header[data-testid="stHeader"] {
            background-color: #ECF0F5;
            height: 2.2rem;
        }
        .block-container {
            padding-top: 2.6rem !important;
            padding-bottom: 2rem !important;
            padding-left: 1.5rem !important;
            padding-right: 1.5rem !important;
            max-width: 1400px;
        }

        /* ===================== SIDEBAR KIỂU SMAS / ADMINLTE ===================== */
        section[data-testid="stSidebar"] {
            background-color: #222D32 !important;
            border-right: 1px solid #1A2226;
        }
        section[data-testid="stSidebar"] > div:first-child {
            padding-top: 0 !important;
        }
        section[data-testid="stSidebar"] .block-container {
            padding: 0.75rem 0.75rem 1.5rem 0.75rem !important;
        }
        section[data-testid="stSidebar"] p,
        section[data-testid="stSidebar"] span,
        section[data-testid="stSidebar"] label,
        section[data-testid="stSidebar"] .stCaption {
            color: #CBD5E1 !important;
            font-size: 13px !important;
        }
        section[data-testid="stSidebar"] hr {
            border-color: #324148 !important;
            margin: 0.65rem 0 !important;
        }

        /* Input / Select trong sidebar giữ nền trắng chữ đen để đồng bộ dropdown popover */
        section[data-testid="stSidebar"] input,
        section[data-testid="stSidebar"] div[data-baseweb="select"] > div {
            background-color: #FFFFFF !important;
            color: #111827 !important;
            border-radius: 3px !important;
            border: 1px solid #475569 !important;
            min-height: 34px !important;
            font-size: 13px !important;
        }
        section[data-testid="stSidebar"] div[data-baseweb="select"] span,
        section[data-testid="stSidebar"] div[data-baseweb="select"] div {
            color: #111827 !important;
        }

        /* Biến radio trong sidebar thành menu cây dọc chuẩn SMAS 4.0 */
        section[data-testid="stSidebar"] div[role="radiogroup"] {
            gap: 2px !important;
        }
        section[data-testid="stSidebar"] div[role="radiogroup"] label {
            display: flex !important;
            align-items: center !important;
            width: 100% !important;
            padding: 7px 10px !important;
            margin: 0 !important;
            border-radius: 2px !important;
            border-left: 3px solid transparent !important;
            background-color: transparent !important;
            cursor: pointer !important;
            transition: background-color 0.12s ease;
        }
        section[data-testid="stSidebar"] div[role="radiogroup"] label > div:first-child {
            display: none !important;
        }
        section[data-testid="stSidebar"] div[role="radiogroup"] label:hover {
            background-color: #2C3B41 !important;
        }
        section[data-testid="stSidebar"] div[role="radiogroup"] label:hover p {
            color: #FFFFFF !important;
        }
        section[data-testid="stSidebar"] div[role="radiogroup"] label:has(input:checked) {
            background-color: #1A2226 !important;
            border-left: 3px solid #3C8DBC !important;
        }
        section[data-testid="stSidebar"] div[role="radiogroup"] label:has(input:checked) p {
            color: #FFFFFF !important;
            font-weight: 600 !important;
        }

        /* Expander trong sidebar */
        section[data-testid="stSidebar"] details {
            background-color: #1D272B !important;
            border: 1px solid #314047 !important;
            border-radius: 3px !important;
        }
        section[data-testid="stSidebar"] details summary p {
            color: #E2E8F0 !important;
            font-size: 12.5px !important;
            font-weight: 600 !important;
        }

        /* Nút trong sidebar */
        section[data-testid="stSidebar"] button {
            border-radius: 3px !important;
            font-size: 12.5px !important;
            padding: 0.35rem 0.65rem !important;
            min-height: 32px !important;
        }

        .smas-brand {
            background-color: #1A2226;
            border-bottom: 2px solid #3C8DBC;
            margin: -0.75rem -0.75rem 0.75rem -0.75rem;
            padding: 0.8rem 0.9rem;
        }
        .smas-brand-title {
            font-size: 15px;
            font-weight: 700;
            color: #FFFFFF;
            letter-spacing: 0.02em;
            line-height: 1.25;
        }
        .smas-brand-sub {
            font-size: 11.5px;
            color: #94A3B8;
            margin-top: 2px;
        }
        .smas-nav-label {
            font-size: 11px;
            font-weight: 700;
            color: #8AA4AF;
            text-transform: uppercase;
            letter-spacing: 0.05em;
            margin: 0.55rem 0 0.3rem 0.15rem;
        }
        .smas-sb-status-ok {
            background: #143628;
            border: 1px solid #1F6F4E;
            color: #A7F3D0;
            border-radius: 3px;
            padding: 6px 8px;
            font-size: 12px;
            line-height: 1.35;
        }
        .smas-sb-status-err {
            background: #3B181B;
            border: 1px solid #882830;
            color: #FECACA;
            border-radius: 3px;
            padding: 6px 8px;
            font-size: 12px;
            line-height: 1.35;
        }

        /* ===================== TOP SESSION BAR (PHIÊN LÀM VIỆC) ===================== */
        .smas-topbar {
            background-color: #FFFFFF;
            border: 1px solid #D2D6DE;
            border-top: 3px solid #2B6CB0;
            border-radius: 3px;
            padding: 0.55rem 0.95rem;
            margin-bottom: 0.85rem;
            display: flex;
            flex-wrap: wrap;
            justify-content: space-between;
            align-items: center;
            gap: 0.5rem;
        }
        .smas-breadcrumb {
            font-size: 13.5px;
            color: #4B5563;
            font-weight: 500;
        }
        .smas-breadcrumb strong {
            color: #111827;
            font-weight: 700;
        }
        .smas-session-meta {
            display: flex;
            flex-wrap: wrap;
            gap: 0.9rem;
            font-size: 12px;
            color: #4B5563;
        }
        .smas-session-meta b {
            color: #1F2937;
            font-weight: 600;
        }
        .smas-session-meta code {
            background: #F1F5F9;
            color: #1E3A5F;
            padding: 1px 5px;
            border-radius: 2px;
            font-size: 11.5px;
        }

        /* ===================== PANEL BOX CHUẨN ERP (PHẲNG, RÕ KHU) ===================== */
        div[data-testid="stVerticalBlockBorderWrapper"]:has(> div > [data-testid="stVerticalBlock"] > [data-testid="stElementContainer"] .smas-panel-anchor),
        div[data-testid="stVerticalBlockBorderWrapper"]:has(> div > [data-testid="stVerticalBlock"] > .element-container .smas-panel-anchor) {
            background-color: #FFFFFF !important;
            border: 1px solid #D2D6DE !important;
            border-radius: 3px !important;
            padding: 0.75rem 0.95rem 0.9rem 0.95rem !important;
            box-shadow: 0 1px 1px rgba(0, 0, 0, 0.04);
            margin-bottom: 0.75rem;
        }

        .smas-panel-head {
            background-color: #F4F6F9;
            border-bottom: 1px solid #D2D6DE;
            margin: -0.75rem -0.95rem 0.8rem -0.95rem;
            padding: 0.5rem 0.95rem;
            display: flex;
            justify-content: space-between;
            align-items: center;
            gap: 0.5rem;
            border-radius: 2px 2px 0 0;
        }
        .smas-panel-title {
            font-size: 13.5px;
            font-weight: 700;
            color: #1F2937;
        }
        .smas-panel-ref {
            font-family: "Consolas", monospace;
            font-size: 11.5px;
            color: #475569;
            background: #E5EBF2;
            padding: 1px 6px;
            border-radius: 2px;
        }
        .smas-panel-note {
            font-size: 12.5px;
            color: #4B5563;
            margin: -0.35rem 0 0.65rem 0;
        }

        /* Bỏ viền lồng nhau của st.form bên trong panel */
        div[data-testid="stForm"] {
            border: none !important;
            padding: 0 !important;
            background: transparent !important;
        }

        /* ===================== CONTROLS: INPUT, BUTTON, METRIC, TABLE ===================== */
        .main input, .main textarea, .main div[data-baseweb="select"] > div {
            border-radius: 3px !important;
            border: 1px solid #C5CED6 !important;
            background-color: #FFFFFF !important;
            color: #111827 !important;
            font-size: 13px !important;
            min-height: 34px !important;
        }
        .main label, .main .stTextInput label, .main .stNumberInput label,
        .main .stSelectbox label, .main .stDateInput label, .main .stTextArea label {
            color: #374151 !important;
            font-size: 12.5px !important;
            font-weight: 600 !important;
            margin-bottom: 2px !important;
        }

        button[kind="primary"] {
            background-color: #2B6CB0 !important;
            border: 1px solid #245C96 !important;
            color: #FFFFFF !important;
            border-radius: 3px !important;
            font-size: 13px !important;
            font-weight: 600 !important;
            min-height: 34px !important;
            padding: 0.3rem 0.9rem !important;
        }
        button[kind="primary"]:hover {
            background-color: #205287 !important;
            border-color: #1B4673 !important;
        }
        button[kind="secondary"] {
            background-color: #F4F6F9 !important;
            border: 1px solid #C5CED6 !important;
            color: #1F2937 !important;
            border-radius: 3px !important;
            font-size: 13px !important;
            font-weight: 500 !important;
            min-height: 34px !important;
            padding: 0.3rem 0.85rem !important;
        }
        button[kind="secondary"]:hover {
            background-color: #E5EBF2 !important;
            border-color: #94A3B8 !important;
        }

        /* Metric kiểu dải thống kê gọn phẳng */
        div[data-testid="stMetric"] {
            background-color: #F8FAFC;
            border: 1px solid #D2D6DE;
            border-left: 3px solid #2B6CB0;
            border-radius: 2px;
            padding: 0.5rem 0.75rem;
        }
        div[data-testid="stMetricLabel"] p {
            color: #4B5563 !important;
            font-size: 12px !important;
            font-weight: 600 !important;
        }
        div[data-testid="stMetricValue"] {
            color: #111827 !important;
            font-size: 1.25rem !important;
            font-weight: 700 !important;
        }

        /* Sub-tabs (nếu dùng trong 1 trang) kiểu gạch chân phẳng cổ điển */
        div[data-baseweb="tab-list"] {
            gap: 0 !important;
            border-bottom: 1px solid #D2D6DE;
            margin-bottom: 0.75rem;
            background: #FFFFFF;
            padding: 0 0.5rem;
            border-radius: 3px 3px 0 0;
        }
        button[data-baseweb="tab"] {
            background: transparent !important;
            color: #4B5563 !important;
            font-size: 13px !important;
            font-weight: 600 !important;
            padding: 0.55rem 0.95rem !important;
            border-bottom: 2px solid transparent !important;
            border-radius: 0 !important;
        }
        button[data-baseweb="tab"][aria-selected="true"] {
            color: #2B6CB0 !important;
            border-bottom: 2px solid #2B6CB0 !important;
        }
        div[data-baseweb="tab-highlight"] {
            display: none !important;
        }

        /* DataFrame viền sắc gọn */
        div[data-testid="stDataFrame"] {
            border: 1px solid #D2D6DE;
            border-radius: 2px;
        }

        /* Thanh chân trang hiển thị nguồn View kỹ thuật */
        .smas-view-footer {
            margin-top: 0.75rem;
            padding: 0.4rem 0.75rem;
            background: #E4EAF1;
            border: 1px solid #CBD5E1;
            border-radius: 2px;
            font-size: 11.5px;
            color: #475569;
        }
        .smas-view-footer code {
            color: #1E3A5F;
            font-size: 11px;
        }
        </style>
        """,
        unsafe_allow_html=True,
    )


def render_session_topbar(
    role_label: str,
    module_label: str,
    role_name: str,
    user_name: str,
    database: str,
    ref_date_str: str,
) -> None:
    """Thanh phiên làm việc phía trên giống thanh trạng thái đầu trang của SMAS 4.0."""
    st.markdown(
        f"""
        <div class="smas-topbar">
            <div class="smas-breadcrumb">
                FitLife Hub &nbsp;›&nbsp; {html.escape(role_label)} &nbsp;›&nbsp; <strong>{html.escape(module_label)}</strong>
            </div>
            <div class="smas-session-meta">
                <span>Role: <code>{html.escape(role_name)}</code></span>
                <span>Tài khoản SQL: <code>{html.escape(user_name)}</code></span>
                <span>CSDL: <b>{html.escape(database)}</b></span>
                <span>Mốc dữ liệu: <b>{html.escape(ref_date_str)}</b></span>
            </div>
        </div>
        """,
        unsafe_allow_html=True,
    )


def render_panel_header(title: str, sql_ref: str = "", note: str = "") -> None:
    """Tiêu đề hộp chức năng (Box Header) phẳng đặc trưng hệ thống ERP/SMAS."""
    ref_html = f'<span class="smas-panel-ref">{html.escape(sql_ref)}</span>' if sql_ref else ""
    note_html = f'<div class="smas-panel-note">{html.escape(note)}</div>' if note else ""
    st.markdown(
        f"""
        <div class="smas-panel-head smas-panel-anchor">
            <span class="smas-panel-title">{html.escape(title)}</span>
            {ref_html}
        </div>
        {note_html}
        """,
        unsafe_allow_html=True,
    )


def render_view_footer(views_used: Sequence[str]) -> None:
    """Chú thích gọn danh sách đối tượng SQL sử dụng cho trang hiện tại."""
    joined = ", ".join(f"<code>{html.escape(v)}</code>" for v in views_used)
    st.markdown(
        f'<div class="smas-view-footer"><b>Nguồn dữ liệu SQL (Step 3/4):</b> {joined}</div>',
        unsafe_allow_html=True,
    )


def fmt_vnd(val) -> str:
    if val is None or (isinstance(val, float) and pd.isna(val)):
        return "0 đ"
    try:
        return f"{float(val):,.0f} đ".replace(",", ".")
    except Exception:
        return str(val)


def render_db_error(err: FitLifeDBError) -> None:
    f = err.friendly
    if f.category == "RBAC":
        st.error(f"**{f.title}** — {f.message}")
    elif f.category in ("RB", "SP", "UNIQUE", "CONSTRAINT"):
        st.warning(f"**{f.title}** — {f.message}")
    else:
        st.error(f"**{f.title}** — {f.message}")
    with st.expander("Chi tiết mã lỗi SQL Server"):
        st.code(f.raw, language="text")


def id_input_with_regen(label: str, state_key: str) -> int:
    """Ô nhập mã định danh bigint giữ nguyên giá trị để kiểm chứng Idempotent Retry."""
    if state_key not in st.session_state:
        st.session_state[state_key] = generate_bigint_id()
    c1, c2 = st.columns([3, 1], vertical_alignment="bottom")
    with c1:
        val = st.number_input(
            label,
            min_value=1,
            step=1,
            key=state_key,
            format="%d",
            help="Giữ nguyên mã khi gửi lại để kiểm tra Idempotent Retry của usp_TV2_*.",
        )
    with c2:
        if st.button("Mã mới", key=f"btn_regen_{state_key}", use_container_width=True):
            st.session_state[state_key] = generate_bigint_id()
            st.rerun()
    return int(val)


def render_rbac_probe_panel(
    cfg: DBConfig,
    as_user: str,
    role_name: str,
    probes: List[Tuple[str, str, str]],
) -> None:
    """Bảng kiểm thử phân quyền thực tế (EXECUTE AS USER + ROLLBACK)."""
    with st.container(border=True):
        render_panel_header(
            f"Kiểm tra phân quyền truy cập ({role_name})",
            sql_ref=f"EXECUTE AS USER = '{as_user}'",
            note="Thực thi trực tiếp trên SQL Server dưới quyền của vai trò hiện tại; các lệnh ghi tự động ROLLBACK.",
        )
        for idx, (title, expected, sql) in enumerate(probes):
            c1, c2 = st.columns([5, 1], vertical_alignment="center")
            with c1:
                st.markdown(f"**Ca {idx + 1}: {title}** &nbsp;|&nbsp; Kỳ vọng: `{expected}`")
                st.code(sql, language="sql")
            with c2:
                if st.button("Thực thi", key=f"probe_{as_user}_{idx}", use_container_width=True):
                    ok, msg = exec_sql_probe(cfg, sql, as_user=as_user, rollback_after=True)
                    st.session_state[f"probe_res_{as_user}_{idx}"] = (ok, msg)
            if f"probe_res_{as_user}_{idx}" in st.session_state:
                ok, msg = st.session_state[f"probe_res_{as_user}_{idx}"]
                if ok:
                    st.success(msg)
                else:
                    st.error(msg)
            if idx < len(probes) - 1:
                st.divider()

