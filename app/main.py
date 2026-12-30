"""
FitLife Hub - App Demo theo User Views & RBAC (TV3 - Nhiệm vụ W5)
Phong cách phiên làm việc phần mềm quản trị (SMAS 4.0 / Enterprise Portal).
Chạy: .\app\run_app.ps1  hoặc  streamlit run .\app\main.py
"""
from __future__ import annotations

import datetime as dt
import html
import re
import sys
from pathlib import Path

_APP_DIR = str(Path(__file__).resolve().parent)
if _APP_DIR not in sys.path:
    sys.path.insert(0, _APP_DIR)

import streamlit as st

import views_hlv
import views_hoivien
import views_letan
import views_quanly
from components import inject_enterprise_css, render_session_topbar
from db import DBConfig, ROLE_CONFIG, detect_odbc_driver, test_connection

st.set_page_config(
    page_title="FitLife Hub – Hệ thống Quản lý Vận hành",
    layout="wide",
    initial_sidebar_state="expanded",
)

inject_enterprise_css()

ROLE_MODULES = {
    "rl_LeTan": views_letan.MODULES,
    "rl_HoiVien": views_hoivien.MODULES,
    "rl_HLV": views_hlv.MODULES,
    "rl_QuanLy": views_quanly.MODULES,
}

# Khởi tạo tham số mặc định cho phiên làm việc
defaults = {
    "db_server": r".\SQLEXPRESS",
    "db_name": "FitLife_TV2_W3Log",
    "db_driver": detect_odbc_driver(),
    "db_auth": "Windows Authentication",
    "db_user": "sa",
    "db_pass": "",
    "time_mode": "Dữ liệu mẫu (15/12/2025)",
}
for k, v in defaults.items():
    if k not in st.session_state:
        st.session_state[k] = v

# ----------------------------------------------------------------------
# SIDEBAR TRÁI KIỂU SMAS 4.0: THƯƠNG HIỆU -> PHIÊN ROLE -> MENU CHỨC NĂNG
# ----------------------------------------------------------------------
with st.sidebar:
    st.markdown(
        """
        <div class="smas-brand">
            <div class="smas-brand-title">FITLIFE HUB</div>
            <div class="smas-brand-sub">Hệ thống Quản lý Vận hành • Nhóm 02</div>
        </div>
        """,
        unsafe_allow_html=True,
    )

    st.markdown('<div class="smas-nav-label">Phiên làm việc</div>', unsafe_allow_html=True)
    role_key = st.selectbox(
        "Vai trò đăng nhập",
        list(ROLE_CONFIG.keys()),
        label_visibility="collapsed",
        key="active_role_key",
    )
    rcfg = ROLE_CONFIG[role_key]
    active_role = rcfg["role"]

    st.markdown('<div class="smas-nav-label">Danh mục chức năng</div>', unsafe_allow_html=True)
    active_module = st.radio(
        "Menu chức năng",
        ROLE_MODULES[active_role],
        label_visibility="collapsed",
        key=f"nav_mod_{active_role}",
    )

    st.divider()

    cfg = DBConfig(
        server=st.session_state["db_server"],
        database=st.session_state["db_name"],
        driver=st.session_state["db_driver"],
        trusted_connection=(st.session_state["db_auth"] == "Windows Authentication"),
        username=st.session_state["db_user"],
        password=st.session_state["db_pass"],
    )

    st.markdown('<div class="smas-nav-label">Kết nối cơ sở dữ liệu</div>', unsafe_allow_html=True)
    if st.button("Kiểm tra kết nối SQL", type="primary", use_container_width=True):
        ok, msg = test_connection(cfg)
        st.session_state["conn_status"] = (ok, msg)

    if "conn_status" in st.session_state:
        ok, msg = st.session_state["conn_status"]
        cls = "smas-sb-status-ok" if ok else "smas-sb-status-err"
        safe = re.sub(r"`([^`]+)`", r"<b>\1</b>", html.escape(msg))
        st.markdown(f'<div class="{cls}">{safe}</div>', unsafe_allow_html=True)
    else:
        st.caption(f"{cfg.server} / {cfg.database}")

    with st.expander("Cấu hình CSDL & Mốc thời gian", expanded=False):
        st.text_input("Server / Instance", key="db_server")
        st.text_input("Database", key="db_name")
        st.text_input("ODBC Driver", key="db_driver")
        st.selectbox("Xác thực", ["Windows Authentication", "SQL Server Login"], key="db_auth")
        if st.session_state["db_auth"] == "SQL Server Login":
            st.text_input("SQL Username", key="db_user")
            st.text_input("SQL Password", type="password", key="db_pass")
        st.selectbox(
            "Mốc dữ liệu mặc định",
            ["Dữ liệu mẫu (15/12/2025)", "Thời gian hiện tại (Now)"],
            key="time_mode",
        )

    with st.expander("Gợi ý mã thử nghiệm (SMALL)", expanded=False):
        st.markdown(
            "- HV gói tự do: `MaHV = 1`, `CCCD = 000000000001`\n"
            "- HV có gói PT: `MaHV = 3, 6, 9, 12`\n"
            "- HLV CN 1: `MaNV = 101..106`\n"
            "- Lễ tân CN 1..12: `MaNV = 100..1200`"
        )

default_ref_dt = (
    dt.datetime(2025, 12, 15, 20, 0, 0)
    if "2025" in st.session_state["time_mode"]
    else dt.datetime.now().replace(microsecond=0)
)

# ----------------------------------------------------------------------
# THANH PHIÊN LÀM VIỆC & NỘI DUNG CHỨC NĂNG ĐANG CHỌN
# ----------------------------------------------------------------------
render_session_topbar(
    role_label=rcfg["short"],
    module_label=active_module,
    role_name=rcfg["role"],
    user_name=rcfg["user"],
    database=cfg.database,
    ref_date_str=default_ref_dt.strftime("%d/%m/%Y %H:%M"),
)

if active_role == "rl_LeTan":
    views_letan.render(cfg, default_ref_dt, active_module)
elif active_role == "rl_HoiVien":
    views_hoivien.render(cfg, default_ref_dt, active_module)
elif active_role == "rl_HLV":
    views_hlv.render(cfg, default_ref_dt, active_module)
else:
    views_quanly.render(cfg, default_ref_dt, active_module)
