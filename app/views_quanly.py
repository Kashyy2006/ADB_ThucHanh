"""Các màn hình báo cáo & điều hành của Quản lý (rl_QuanLy / u_test_quanly)."""
from __future__ import annotations

import datetime as dt

import pandas as pd
import streamlit as st

from components import (
    fmt_vnd,
    render_db_error,
    render_panel_header,
    render_rbac_probe_panel,
    render_view_footer,
)
from db import DBConfig, FitLifeDBError, exec_proc_multi, query_df

USER = "u_test_quanly"
ROLE = "rl_QuanLy"
CHART_COLOR = "#3C8DBC"

MODULES = [
    "Doanh thu & Bán chạy",
    "Lấp đầy & Check-in",
    "Hiệu suất HLV & Hoa hồng",
    "Chăm sóc HV & Điều hành",
    "Kiểm tra phân quyền",
]


def render(cfg: DBConfig, default_ref_dt: dt.datetime, module: str) -> None:
    if module == MODULES[0]:
        _page_doanhthu(cfg)
    elif module == MODULES[1]:
        _page_lapday(cfg)
    elif module == MODULES[2]:
        _page_hlv_hoahong(cfg)
    elif module == MODULES[3]:
        _page_chamsoc_dieuhanh(cfg)
    else:
        render_rbac_probe_panel(
            cfg,
            as_user=USER,
            role_name=ROLE,
            probes=[
                ("UPDATE trực tiếp bảng HOA_DON (ép ghi qua Stored Procedure)", "DENY (Msg 229)", "UPDATE dbo.HOA_DON SET GiamGia = 0 WHERE MaHD = -1;"),
                ("SELECT trực tiếp bảng gốc HOI_VIEN (ép đọc qua User View)", "DENY (Msg 229)", "SELECT TOP (5) * FROM dbo.HOI_VIEN;"),
                ("Gọi thủ tục đánh giá HLV thay hội viên (usp_DanhGiaPT)", "DENY (Msg 229)", "EXEC dbo.usp_DanhGiaPT @MaHV = 3, @MaLichPT = 31, @SoSao = 5, @NhanXet = N'Test';"),
            ],
        )
        render_view_footer(["RBAC: rl_QuanLy"])


def _page_doanhthu(cfg: DBConfig) -> None:
    with st.container(border=True):
        render_panel_header(
            "Doanh thu tháng theo chi nhánh (Extract Table W2)",
            sql_ref="dbo.v_UV_QuanLy_DoanhThuThang",
            note="Đọc từ bảng tổng hợp TK_DOANH_THU_THANG (Step 5.6 - 06_optimization.sql).",
        )
        c_act, _ = st.columns([2, 5])
        if c_act.button("Làm mới bảng tổng hợp doanh thu", use_container_width=True):
            try:
                exec_proc_multi(cfg, "EXEC dbo.usp_TV2_CapNhatDoanhThuThang;", as_user=USER)
                st.success("Đã cập nhật TK_DOANH_THU_THANG.")
            except FitLifeDBError as e:
                render_db_error(e)

        try:
            df_dt = query_df(
                cfg,
                "SELECT Nam, Thang, MaCN, TenCN, SoHoaDon, TongTruocGiam, TongGiamGia, DoanhThuThuc, CapNhatLuc "
                "FROM dbo.v_UV_QuanLy_DoanhThuThang ORDER BY Nam DESC, Thang DESC, MaCN;",
                as_user=USER,
            )
            if not df_dt.empty:
                df_dt['DoanhThuThuc'] = pd.to_numeric(df_dt['DoanhThuThuc'], errors='coerce').fillna(0.0)
                k1, k2, k3 = st.columns(3)
                k1.metric("Tổng doanh thu thực", fmt_vnd(df_dt["DoanhThuThuc"].sum()))
                k2.metric("Tổng số hóa đơn", f"{int(df_dt['SoHoaDon'].sum()):,}")
                k3.metric("Tổng giảm giá", fmt_vnd(df_dt["TongGiamGia"].sum()))
                st.write("")
                by_cn = (
                    df_dt.groupby("TenCN", as_index=False)["DoanhThuThuc"]
                    .sum()
                    .sort_values("DoanhThuThuc", ascending=False)
                )
                st.bar_chart(by_cn.set_index("TenCN")["DoanhThuThuc"], color=CHART_COLOR)
                with st.expander("Bảng số liệu doanh thu chi tiết theo tháng"):
                    st.dataframe(df_dt, use_container_width=True, hide_index=True)
        except FitLifeDBError as e:
            render_db_error(e)

    c_sp, c_mh = st.columns([4, 6], gap="small")
    with c_sp:
        with st.container(border=True):
            render_panel_header("Tra cứu doanh thu theo khoảng thời gian", sql_ref="dbo.usp_TV2_DoanhThu")
            with st.form("form_ql_dt_sp"):
                dt_cn = st.number_input("Mã chi nhánh (MaCN)", min_value=1, max_value=12, value=1, step=1)
                dt_tu = st.text_input("Từ mốc (ISO +07:00)", value="2025-01-01T00:00:00+07:00")
                dt_den = st.text_input("Đến trước mốc", value="2026-01-01T00:00:00+07:00")
                sub_dt = st.form_submit_button("Tính doanh thu", type="primary", use_container_width=True)
            if sub_dt:
                try:
                    res = exec_proc_multi(
                        cfg,
                        "EXEC dbo.usp_TV2_DoanhThu @MaCN = ?, @Tu = ?, @Den = ?;",
                        (int(dt_cn), dt_tu.strip(), dt_den.strip()),
                        as_user=USER,
                    )
                    if res and not res[0].empty:
                        st.dataframe(res[0], use_container_width=True, hide_index=True)
                    else:
                        st.info("Không có hóa đơn đã thanh toán trong khoảng lọc.")
                except FitLifeDBError as e:
                    render_db_error(e)

    with c_mh:
        with st.container(border=True):
            render_panel_header("Gói dịch vụ & Sản phẩm bán chạy (RB-80)", sql_ref="dbo.v_UV_QuanLy_DoanhThuMatHang")
            try:
                df_mh = query_df(
                    cfg,
                    "SELECT LoaiMatHang, MaMatHang, TenMatHang, "
                    "SUM(TongSoLuongBan) AS TongSoLuongBan, "
                    "SUM(DoanhThuSauGiam) AS TongDoanhThuSauGiam "
                    "FROM dbo.v_UV_QuanLy_DoanhThuMatHang "
                    "GROUP BY LoaiMatHang, MaMatHang, TenMatHang "
                    "ORDER BY TongDoanhThuSauGiam DESC;",
                    as_user=USER,
                )
                st.dataframe(df_mh, use_container_width=True, hide_index=True, height=270)
            except FitLifeDBError as e:
                render_db_error(e)

    render_view_footer(
        ["v_UV_QuanLy_DoanhThuThang", "v_UV_QuanLy_DoanhThuMatHang", "usp_TV2_DoanhThu", "usp_TV2_CapNhatDoanhThuThang"]
    )


def _page_lapday(cfg: DBConfig) -> None:
    with st.container(border=True):
        render_panel_header("Tính tỷ lệ lấp đầy trung bình theo khung giờ (RB-77/79)", sql_ref="dbo.fn_RB_LapDay")
        with st.form("form_ql_lapday"):
            c1, c2, c3, c4 = st.columns([1.2, 2.5, 2.5, 1.5], vertical_alignment="bottom")
            ld_cn = c1.number_input("Mã CN", min_value=1, max_value=12, value=1, step=1)
            ld_tu = c2.text_input("Từ (ISO +07:00)", value="2025-12-15T06:00:00+07:00")
            ld_den = c3.text_input("Đến (ISO +07:00)", value="2025-12-15T20:00:00+07:00")
            sub_ld = c4.form_submit_button("Tính lấp đầy", type="primary", use_container_width=True)
        if sub_ld:
            try:
                df_ld = query_df(
                    cfg,
                    "SELECT * FROM dbo.fn_RB_LapDay(?, ?, ?);",
                    (int(ld_cn), ld_tu.strip(), ld_den.strip()),
                    as_user=USER,
                )
                if not df_ld.empty:
                    r0 = df_ld.iloc[0]
                    m1, m2, m3, m4 = st.columns(4)
                    m1.metric("Sức chứa", int(r0["SucChua"]))
                    m2.metric("Số lượt vào", int(r0["SoLuotVao"]))
                    m3.metric("Lượt mở bất thường", int(r0["SoLuotMoCanXacMinh"]))
                    tl = (
                        f"{float(r0['TyLeTrungBinh']) * 100:.2f}%"
                        if pd.notna(r0["TyLeTrungBinh"])
                        else "Cần xác minh"
                    )
                    m4.metric("Tỷ lệ lấp đầy TB", tl)
                    st.write("")
                    st.dataframe(df_ld, use_container_width=True, hide_index=True)
                else:
                    st.info("Không có dữ liệu (kiểm tra @Den <= thời điểm hiện tại và @Den > @Tu).")
            except FitLifeDBError as e:
                render_db_error(e)

    with st.container(border=True):
        render_panel_header("Mật độ lượt Check-in theo khung giờ", sql_ref="dbo.v_UV_QuanLy_CheckInKhungGio")
        try:
            df_kg = query_df(
                cfg,
                "SELECT KhungGio, SUM(SoLuotCheckIn) AS TongLuotCheckIn, "
                "SUM(SoLuotChuaCheckOut) AS LuotChuaCheckOut "
                "FROM dbo.v_UV_QuanLy_CheckInKhungGio "
                "GROUP BY KhungGio ORDER BY KhungGio;",
                as_user=USER,
            )
            if not df_kg.empty:
                st.bar_chart(df_kg.set_index("KhungGio")["TongLuotCheckIn"], color=CHART_COLOR)
                with st.expander("Bảng số liệu Check-in theo khung giờ"):
                    st.dataframe(df_kg, use_container_width=True, hide_index=True)
        except FitLifeDBError as e:
            render_db_error(e)

    render_view_footer(["fn_RB_LapDay", "v_UV_QuanLy_CheckInKhungGio"])


def _page_hlv_hoahong(cfg: DBConfig) -> None:
    with st.container(border=True):
        render_panel_header("Báo cáo hiệu suất & Đánh giá HLV (RB-81)", sql_ref="dbo.v_UV_QuanLy_HieuSuatHLV")
        try:
            df_hs = query_df(
                cfg,
                "SELECT * FROM dbo.v_UV_QuanLy_HieuSuatHLV ORDER BY SoBuoiHoanThanh DESC, DiemTrungBinh DESC;",
                as_user=USER,
            )
            st.dataframe(df_hs, use_container_width=True, hide_index=True, height=290)
        except FitLifeDBError as e:
            render_db_error(e)

    c_hh1, c_hh2 = st.columns([4, 6], gap="small")
    with c_hh1:
        with st.container(border=True):
            render_panel_header("Tổng hợp hoa hồng PT tháng", sql_ref="dbo.usp_HoaHongPTThang")
            with st.form("form_ql_hhpt"):
                thang_hh = st.date_input("Chọn ngày bất kỳ trong tháng", value=dt.date(2025, 6, 1))
                sub_hh = st.form_submit_button("Tính hoa hồng PT", type="primary", use_container_width=True)
            if sub_hh:
                try:
                    res = exec_proc_multi(
                        cfg,
                        "EXEC dbo.usp_HoaHongPTThang @Thang = ?;",
                        (thang_hh.isoformat(),),
                        as_user=USER,
                    )
                    if res and not res[0].empty:
                        st.dataframe(res[0], use_container_width=True, hide_index=True)
                    else:
                        st.info("Không có buổi PT hoàn thành trong tháng đã chọn.")
                except FitLifeDBError as e:
                    render_db_error(e)

    with c_hh2:
        with st.container(border=True):
            render_panel_header("Đối soát hoa hồng bán sản phẩm", sql_ref="dbo.v_UV_QuanLy_HoaHongBanHang")
            try:
                df_hhbh = query_df(
                    cfg,
                    "SELECT TOP (30) MaCN, TenCN, TenNVLap, MaHD, TenSP, TienSauGiam, "
                    "MucHoaHong, TienHoaHongDuKien, DoiSoat "
                    "FROM dbo.v_UV_QuanLy_HoaHongBanHang ORDER BY ThanhToanLuc DESC;",
                    as_user=USER,
                )
                st.dataframe(df_hhbh, use_container_width=True, hide_index=True, height=260)
            except FitLifeDBError as e:
                render_db_error(e)

    render_view_footer(["v_UV_QuanLy_HieuSuatHLV", "usp_HoaHongPTThang", "v_UV_QuanLy_HoaHongBanHang"])


def _page_chamsoc_dieuhanh(cfg: DBConfig) -> None:
    c_hang, c_care = st.columns([4, 6], gap="small")
    with c_hang:
        with st.container(border=True):
            render_panel_header("Phân bổ hạng hội viên", sql_ref="dbo.v_UV_QuanLy_PhanBoHang")
            try:
                df_pb = query_df(
                    cfg,
                    "SELECT * FROM dbo.v_UV_QuanLy_PhanBoHang ORDER BY NguongChiTieu12Th;",
                    as_user=USER,
                )
                st.dataframe(df_pb, use_container_width=True, hide_index=True)
                if not df_pb.empty:
                    st.bar_chart(df_pb.set_index("TenHang")["SoHoiVien"], color=CHART_COLOR)
            except FitLifeDBError as e:
                render_db_error(e)

    with c_care:
        with st.container(border=True):
            render_panel_header("Danh sách hội viên cần chăm sóc (QT-10)", sql_ref="dbo.v_UV_QuanLy_HoiVienCanChamSoc")
            try:
                df_cs = query_df(
                    cfg,
                    "SELECT TOP (30) MaHV, HoTen, SoDT, HangHienTai, LanCheckInCuoi, "
                    "TongLuotCheckIn, HanGoiXaNhat FROM dbo.v_UV_QuanLy_HoiVienCanChamSoc "
                    "ORDER BY HanGoiXaNhat ASC, LanCheckInCuoi ASC;",
                    as_user=USER,
                )
                st.dataframe(df_cs, use_container_width=True, hide_index=True, height=320)
            except FitLifeDBError as e:
                render_db_error(e)

    c_kk, c_luong = st.columns(2, gap="small")
    with c_kk:
        with st.container(border=True):
            render_panel_header("Kiểm kê & điều chỉnh tồn kho (RB-40)", sql_ref="dbo.usp_KiemKeTon")
            with st.form("form_ql_kiemke"):
                k1, k2, k3 = st.columns(3)
                kk_cn = k1.number_input("MaCN", min_value=1, max_value=12, value=1, step=1)
                kk_sp = k2.number_input("MaSP", min_value=1, max_value=12, value=1, step=1)
                kk_ton = k3.number_input("Tồn thực tế", min_value=-10, value=480, step=1)
                sub_kk = st.form_submit_button("Lưu kiểm kê", type="primary", use_container_width=True)
            if sub_kk:
                try:
                    exec_proc_multi(
                        cfg,
                        "EXEC dbo.usp_KiemKeTon @MaCN = ?, @MaSP = ?, @TonThucTe = ?;",
                        (int(kk_cn), int(kk_sp), int(kk_ton)),
                        as_user=USER,
                    )
                    st.success(f"Đã cập nhật tồn kho (CN={kk_cn}, SP={kk_sp}) = {kk_ton}.")
                except FitLifeDBError as e:
                    render_db_error(e)

    with c_luong:
        with st.container(border=True):
            render_panel_header("Tra cứu mức lương áp dụng (RB-72)", sql_ref="dbo.usp_LuongApDung")
            with st.form("form_ql_luong"):
                l1, l2 = st.columns(2)
                l_nv = l1.number_input("Mã nhân viên (MaNV)", min_value=1, value=101, step=1)
                l_ngay = l2.date_input("Ngày tính lương", value=dt.date(2025, 12, 15))
                sub_l = st.form_submit_button("Tra cứu lương", type="primary", use_container_width=True)
            if sub_l:
                try:
                    res = exec_proc_multi(
                        cfg,
                        "EXEC dbo.usp_LuongApDung @MaNV = ?, @Ngay = ?;",
                        (int(l_nv), l_ngay.isoformat()),
                        as_user=USER,
                    )
                    if res and not res[0].empty:
                        st.success(f"Lương cơ bản áp dụng: **{fmt_vnd(res[0].iloc[0, 0])}**")
                except FitLifeDBError as e:
                    render_db_error(e)

    render_view_footer(["v_UV_QuanLy_PhanBoHang", "v_UV_QuanLy_HoiVienCanChamSoc", "usp_KiemKeTon", "usp_LuongApDung"])

