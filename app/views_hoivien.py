"""Các màn hình nghiệp vụ của Hội viên (rl_HoiVien / u_test_hoivien)."""
from __future__ import annotations

import datetime as dt

import pandas as pd
import streamlit as st

from components import (
    id_input_with_regen,
    render_db_error,
    render_panel_header,
    render_rbac_probe_panel,
    render_view_footer,
)
from db import DBConfig, FitLifeDBError, exec_proc_multi, query_df

USER = "u_test_hoivien"
ROLE = "rl_HoiVien"

MODULES = [
    "Hồ sơ & Gói dịch vụ",
    "Lịch tập PT & Đánh giá",
    "Lịch sử tập & HLV",
    "Kiểm tra phân quyền",
]


def _select_member(cfg: DBConfig) -> int | None:
    try:
        df_members = query_df(
            cfg,
            "SELECT DISTINCT MaHV, HoTen, CCCD_Che, HangHienTai, TongDiemLoyalty "
            "FROM dbo.v_UV_HoiVien_HoSoVaGoi ORDER BY MaHV;",
            as_user=USER,
        )
    except FitLifeDBError as e:
        render_db_error(e)
        return None
    if df_members.empty:
        st.info("Chưa có dữ liệu hội viên.")
        return None

    opts = {
        f"MaHV {r.MaHV} - {r.HoTen} ({r.CCCD_Che}) [{r.HangHienTai}]": int(r.MaHV)
        for r in df_members.itertuples()
    }
    labels = list(opts.keys())
    default_idx = next((i for i, k in enumerate(labels) if k.startswith("MaHV 3 ")), 0)
    with st.container(border=True):
        render_panel_header("Phiên đăng nhập hội viên", sql_ref="dbo.v_UV_HoiVien_HoSoVaGoi")
        chosen_lbl = st.selectbox("Chọn tài khoản hội viên đang thao tác", labels, index=default_idx, key="hv_session_sel")
    return opts[chosen_lbl]


def render(cfg: DBConfig, default_ref_dt: dt.datetime, module: str) -> None:
    if module == MODULES[3]:
        render_rbac_probe_panel(
            cfg,
            as_user=USER,
            role_name=ROLE,
            probes=[
                ("Đọc trực tiếp bảng gốc HOI_VIEN (chứa CCCD hội viên khác)", "DENY (Msg 229)", "SELECT TOP (5) * FROM dbo.HOI_VIEN;"),
                ("Xem View quầy lễ tân v_UV_LeTan_HoiVien (CCCD chưa che)", "DENY (Msg 229)", "SELECT TOP (5) * FROM dbo.v_UV_LeTan_HoiVien;"),
                ("Tự gọi thủ tục xác nhận thanh toán (usp_TV2_XacNhanThanhToan)", "DENY (Msg 229)", "EXEC dbo.usp_TV2_XacNhanThanhToan 1, 999999, N'TIEN_MAT', 100000, '2025-12-16T08:00:00+07:00';"),
                ("Xem báo cáo doanh thu chi nhánh (v_UV_QuanLy_DoanhThuThang)", "DENY (Msg 229)", "SELECT TOP (5) * FROM dbo.v_UV_QuanLy_DoanhThuThang;"),
            ],
        )
        render_view_footer(["RBAC: rl_HoiVien"])
        return

    ma_hv = _select_member(cfg)
    if ma_hv is None:
        return

    if module == MODULES[0]:
        _page_hoso_goi(cfg, ma_hv)
    elif module == MODULES[1]:
        _page_lichpt_danhgia(cfg, ma_hv)
    else:
        _page_lichsu_hlv(cfg, ma_hv)


def _page_hoso_goi(cfg: DBConfig, ma_hv: int) -> None:
    try:
        df_me = query_df(
            cfg,
            "SELECT * FROM dbo.v_UV_HoiVien_HoSoVaGoi WHERE MaHV = ? ORDER BY MaGoiMua;",
            (ma_hv,),
            as_user=USER,
        )
        if not df_me.empty:
            r0 = df_me.iloc[0]
            with st.container(border=True):
                render_panel_header(
                    "Thông tin cá nhân & Hạng thành viên",
                    sql_ref="dbo.v_UV_HoiVien_HoSoVaGoi",
                    note="Số CCCD được che 8 ký tự đầu ngay trong định nghĩa View.",
                )
                m1, m2, m3, m4 = st.columns(4)
                m1.metric("Họ và tên", str(r0["HoTen"]))
                m2.metric("CCCD (đã che)", str(r0["CCCD_Che"]))
                m3.metric("Hạng hiện tại", str(r0["HangHienTai"]))
                m4.metric("Điểm Loyalty", f"{int(r0['TongDiemLoyalty']):,}")

            with st.container(border=True):
                render_panel_header("Danh sách gói dịch vụ đã mua", sql_ref="dbo.v_UV_HoiVien_HoSoVaGoi")
                cols_goi = [
                    "MaGoiMua", "TenGoi", "TenDV", "NhomSuDung",
                    "BatDauHL", "HetHL", "SoLuotMua", "SoLuotCon",
                ]
                st.dataframe(df_me[cols_goi], use_container_width=True, hide_index=True)
    except FitLifeDBError as e:
        render_db_error(e)
    render_view_footer(["v_UV_HoiVien_HoSoVaGoi"])


def _page_lichpt_danhgia(cfg: DBConfig, ma_hv: int) -> None:
    with st.container(border=True):
        render_panel_header("Danh sách lịch PT của hội viên", sql_ref="dbo.v_UV_HoiVien_LichPT")
        try:
            df_pt = query_df(
                cfg,
                "SELECT * FROM dbo.v_UV_HoiVien_LichPT WHERE MaHV = ? ORDER BY BatDau DESC;",
                (ma_hv,),
                as_user=USER,
            )
            st.dataframe(df_pt, use_container_width=True, hide_index=True, height=220)
        except FitLifeDBError as e:
            render_db_error(e)
            df_pt = pd.DataFrame()

    c_left, c_right = st.columns(2, gap="small")
    with c_left:
        with st.container(border=True):
            render_panel_header("Đặt lịch PT mới", sql_ref="dbo.usp_TV2_DatLichPT")
            ma_pt_new = id_input_with_regen("Mã lịch PT (MaLichPT)", "hv_new_mapt")
            try:
                df_goi_pt = query_df(
                    cfg,
                    "SELECT MaGoiMua, TenGoi, HetHL, SoLuotCon FROM dbo.v_UV_HoiVien_HoSoVaGoi "
                    "WHERE MaHV = ? AND NhomSuDung = 'PT';",
                    (ma_hv,),
                    as_user=USER,
                )
                df_hlv = query_df(
                    cfg,
                    "SELECT MaNVHLV, TenHLV, MaCNHienTai, TenCNHienTai FROM dbo.v_UV_DanhMuc_HLV ORDER BY MaNVHLV;",
                    as_user=USER,
                )
            except FitLifeDBError:
                df_goi_pt, df_hlv = pd.DataFrame(), pd.DataFrame()

            with st.form("form_hv_datpt"):
                if not df_goi_pt.empty:
                    g_opts = {
                        f"Gói #{r.MaGoiMua} - {r.TenGoi} (Còn {r.SoLuotCon} buổi | Hạn {r.HetHL})": int(r.MaGoiMua)
                        for r in df_goi_pt.itertuples()
                    }
                    chon_g = st.selectbox("Chọn gói PT", list(g_opts.keys()))
                    goi_id_def = g_opts[chon_g]
                else:
                    st.info("Hội viên chưa có gói PT (có thể nhập thử mã gói để kiểm tra ràng buộc chặn).")
                    goi_id_def = 1
                pt_goi_in = st.number_input("MaGoiMua", min_value=1, value=goi_id_def, step=1)

                if not df_hlv.empty:
                    h_opts = {
                        f"{r.MaNVHLV} - {r.TenHLV} ({r.TenCNHienTai})": (int(r.MaNVHLV), int(r.MaCNHienTai or 1))
                        for r in df_hlv.itertuples()
                    }
                    chon_h = st.selectbox("Chọn Huấn luyện viên", list(h_opts.keys()))
                    hlv_def, cn_def = h_opts[chon_h]
                else:
                    hlv_def, cn_def = 101, 1

                c1, c2 = st.columns(2)
                bd_in = c1.text_input("Bắt đầu (ISO +07:00)", value="2025-12-19T08:00:00+07:00")
                kt_in = c2.text_input("Kết thúc (ISO +07:00)", value="2025-12-19T09:00:00+07:00")
                sub_book = st.form_submit_button("Đăng ký lịch PT", type="primary", use_container_width=True)
            if sub_book:
                try:
                    res = exec_proc_multi(
                        cfg,
                        """
                        EXEC dbo.usp_TV2_DatLichPT
                            @MaLichPT = ?, @MaHV = ?, @MaGoiMua = ?, @MaNVHLV = ?,
                            @MaCN = ?, @BatDau = ?, @KetThuc = ?;
                        """,
                        (ma_pt_new, ma_hv, int(pt_goi_in), hlv_def, cn_def, bd_in.strip(), kt_in.strip()),
                        as_user=USER,
                    )
                    st.success(f"Đã đặt lịch MaLichPT = {ma_pt_new}.")
                    if res:
                        st.dataframe(res[0], use_container_width=True, hide_index=True)
                except FitLifeDBError as e:
                    render_db_error(e)

    with c_right:
        with st.container(border=True):
            render_panel_header("Hủy lịch PT đã đặt", sql_ref="dbo.usp_TV2_ChuyenTrangThaiPT")
            with st.form("form_hv_huypt"):
                da_dat = df_pt[df_pt["TrangThaiPT"] == "DA_DAT"] if not df_pt.empty else pd.DataFrame()
                def_cancel = int(da_dat.iloc[0]["MaLichPT"]) if not da_dat.empty else 1
                cancel_id = st.number_input("Mã lịch PT cần hủy", min_value=1, value=def_cancel, step=1)
                sub_cancel = st.form_submit_button("Xác nhận hủy lịch", use_container_width=True)
            if sub_cancel:
                try:
                    exec_proc_multi(
                        cfg,
                        "EXEC dbo.usp_TV2_ChuyenTrangThaiPT @MaLichPT = ?, @MaHV = ?, @TrangThai = N'DA_HUY';",
                        (int(cancel_id), ma_hv),
                        as_user=USER,
                    )
                    st.success(f"Đã hủy MaLichPT = {cancel_id} và hoàn lại buổi giữ trong gói.")
                except FitLifeDBError as e:
                    render_db_error(e)

        with st.container(border=True):
            render_panel_header("Đánh giá buổi PT hoàn thành", sql_ref="dbo.usp_DanhGiaPT")
            with st.form("form_hv_danhgia"):
                ht_rows = df_pt[df_pt["TrangThaiPT"] == "HOAN_THANH"] if not df_pt.empty else pd.DataFrame()
                chua_dg = ht_rows[ht_rows["SoSao"].isna()] if not ht_rows.empty else pd.DataFrame()
                def_dg_id = (
                    int(chua_dg.iloc[0]["MaLichPT"])
                    if not chua_dg.empty
                    else (int(ht_rows.iloc[0]["MaLichPT"]) if not ht_rows.empty else 1)
                )
                dg_mapt = st.number_input("Mã lịch PT đã hoàn thành", min_value=1, value=def_dg_id, step=1)
                dg_sao = st.slider("Mức đánh giá (1 – 5 sao)", min_value=1, max_value=5, value=5)
                dg_nx = st.text_area("Nhận xét", value="HLV hướng dẫn tận tình, đúng kỹ thuật.", height=70)
                sub_dg = st.form_submit_button("Gửi đánh giá", type="primary", use_container_width=True)
            if sub_dg:
                try:
                    exec_proc_multi(
                        cfg,
                        "EXEC dbo.usp_DanhGiaPT @MaHV = ?, @MaLichPT = ?, @SoSao = ?, @NhanXet = ?;",
                        (ma_hv, int(dg_mapt), int(dg_sao), dg_nx.strip() or None),
                        as_user=USER,
                    )
                    st.success(f"Đã lưu đánh giá {dg_sao} sao cho MaLichPT = {dg_mapt}.")
                except FitLifeDBError as e:
                    render_db_error(e)

    render_view_footer(["v_UV_HoiVien_LichPT", "v_UV_DanhMuc_HLV", "usp_TV2_DatLichPT", "usp_TV2_ChuyenTrangThaiPT", "usp_DanhGiaPT"])


def _page_lichsu_hlv(cfg: DBConfig, ma_hv: int) -> None:
    with st.container(border=True):
        render_panel_header("Lịch sử Check-in / Check-out", sql_ref="dbo.v_UV_HoiVien_LichSuCheckIn")
        try:
            df_ci = query_df(
                cfg,
                "SELECT * FROM dbo.v_UV_HoiVien_LichSuCheckIn WHERE MaHV = ? ORDER BY GioVao DESC;",
                (ma_hv,),
                as_user=USER,
            )
            st.dataframe(df_ci, use_container_width=True, hide_index=True, height=240)
        except FitLifeDBError as e:
            render_db_error(e)

    with st.container(border=True):
        render_panel_header("Danh sách Huấn luyện viên đang công tác", sql_ref="dbo.v_UV_DanhMuc_HLV")
        try:
            df_hlv_all = query_df(
                cfg,
                "SELECT * FROM dbo.v_UV_DanhMuc_HLV ORDER BY MaCNHienTai, MaNVHLV;",
                as_user=USER,
            )
            st.dataframe(df_hlv_all, use_container_width=True, hide_index=True, height=260)
        except FitLifeDBError as e:
            render_db_error(e)

    render_view_footer(["v_UV_HoiVien_LichSuCheckIn", "v_UV_DanhMuc_HLV"])
