"""Các màn hình nghiệp vụ của Huấn luyện viên (rl_HLV / u_test_hlv)."""
from __future__ import annotations

import datetime as dt

import pandas as pd
import streamlit as st

from components import (
    render_db_error,
    render_panel_header,
    render_rbac_probe_panel,
    render_view_footer,
)
from db import DBConfig, FitLifeDBError, exec_proc_multi, query_df

USER = "u_test_hlv"
ROLE = "rl_HLV"

MODULES = [
    "Lịch dạy PT",
    "Đánh giá học viên",
    "Kiểm tra phân quyền",
]


def _select_trainer(cfg: DBConfig) -> int | None:
    try:
        df_hlv = query_df(
            cfg,
            "SELECT MaNVHLV, TenHLV, TenCNHienTai, SoDanhGia, DiemTrungBinh, TrangThaiDanhGia "
            "FROM dbo.v_UV_DanhMuc_HLV ORDER BY MaNVHLV;",
            as_user=USER,
        )
    except FitLifeDBError as e:
        render_db_error(e)
        return None
    if df_hlv.empty:
        st.info("Chưa có dữ liệu HLV.")
        return None
    opts = {
        f"HLV {r.MaNVHLV} - {r.TenHLV} ({r.TenCNHienTai})": int(r.MaNVHLV)
        for r in df_hlv.itertuples()
    }
    with st.container(border=True):
        render_panel_header("Phiên đăng nhập Huấn luyện viên", sql_ref="dbo.v_UV_DanhMuc_HLV")
        chosen = st.selectbox("Chọn tài khoản HLV đang thao tác", list(opts.keys()), key="hlv_session_sel")
    return opts[chosen]


def render(cfg: DBConfig, default_ref_dt: dt.datetime, module: str) -> None:
    if module == MODULES[2]:
        render_rbac_probe_panel(
            cfg,
            as_user=USER,
            role_name=ROLE,
            probes=[
                ("Xem View hồ sơ đầy đủ có CCCD (v_UV_LeTan_HoiVien)", "DENY (Msg 229)", "SELECT TOP (5) * FROM dbo.v_UV_LeTan_HoiVien;"),
                ("Xem báo cáo doanh thu chi nhánh (v_UV_QuanLy_DoanhThuThang)", "DENY (Msg 229)", "SELECT TOP (5) * FROM dbo.v_UV_QuanLy_DoanhThuThang;"),
                ("Gọi thủ tục kiểm kê tồn kho (usp_KiemKeTon)", "DENY (Msg 229)", "EXEC dbo.usp_KiemKeTon @MaCN = 1, @MaSP = 1, @TonThucTe = 100;"),
                ("Xem trực tiếp bảng gốc LICH_SU_LUONG", "DENY (Msg 229)", "SELECT TOP (5) * FROM dbo.LICH_SU_LUONG;"),
            ],
        )
        render_view_footer(["RBAC: rl_HLV"])
        return

    ma_hlv = _select_trainer(cfg)
    if ma_hlv is None:
        return

    if module == MODULES[0]:
        _page_lichday(cfg, ma_hlv)
    else:
        _page_danhgia(cfg, ma_hlv)


def _page_lichday(cfg: DBConfig, ma_hlv: int) -> None:
    with st.container(border=True):
        render_panel_header(
            "Lịch dạy PT được phân công",
            sql_ref="dbo.v_UV_HLV_LichDay",
            note="Ẩn hoàn toàn CCCD, SĐT, Email và thông tin hóa đơn của học viên.",
        )
        try:
            df_lich = query_df(
                cfg,
                "SELECT * FROM dbo.v_UV_HLV_LichDay WHERE MaNVHLV = ? ORDER BY BatDau DESC;",
                (ma_hlv,),
                as_user=USER,
            )
            c1, c2, c3 = st.columns(3)
            c1.metric("Tổng số buổi", len(df_lich))
            c2.metric("Đã hoàn thành", int((df_lich["TrangThaiPT"] == "HOAN_THANH").sum()) if not df_lich.empty else 0)
            c3.metric("Đang chờ dạy (DA_DAT)", int((df_lich["TrangThaiPT"] == "DA_DAT").sum()) if not df_lich.empty else 0)
            st.write("")
            st.dataframe(df_lich, use_container_width=True, hide_index=True, height=280)
        except FitLifeDBError as e:
            render_db_error(e)
            df_lich = pd.DataFrame()

    with st.container(border=True):
        render_panel_header(
            "Xác nhận hoàn thành / Hủy buổi PT",
            sql_ref="dbo.usp_TV2_ChuyenTrangThaiPT",
            note="Buổi PT chỉ chuyển HOAN_THANH khi hội viên đã check-in PT và đã qua giờ kết thúc (QT-05).",
        )
        with st.form("form_hlv_tt"):
            da_dat = df_lich[df_lich["TrangThaiPT"] == "DA_DAT"] if not df_lich.empty else pd.DataFrame()
            if not da_dat.empty:
                def_pt, def_hv = int(da_dat.iloc[0]["MaLichPT"]), int(da_dat.iloc[0]["MaHV"])
            elif not df_lich.empty:
                def_pt, def_hv = int(df_lich.iloc[0]["MaLichPT"]), int(df_lich.iloc[0]["MaHV"])
            else:
                def_pt, def_hv = 1, 1
            col1, col2, col3, col4 = st.columns([2, 2, 2, 2], vertical_alignment="bottom")
            in_mapt = col1.number_input("Mã lịch PT", min_value=1, value=def_pt, step=1)
            in_mahv = col2.number_input("Mã hội viên", min_value=1, value=def_hv, step=1)
            in_tt = col3.selectbox("Trạng thái cập nhật", ["HOAN_THANH", "DA_HUY"])
            sub = col4.form_submit_button("Cập nhật", type="primary", use_container_width=True)
        if sub:
            try:
                res = exec_proc_multi(
                    cfg,
                    "EXEC dbo.usp_TV2_ChuyenTrangThaiPT @MaLichPT = ?, @MaHV = ?, @TrangThai = ?;",
                    (int(in_mapt), int(in_mahv), in_tt),
                    as_user=USER,
                )
                st.success(f"Đã chuyển MaLichPT = {in_mapt} sang trạng thái {in_tt}.")
                if res:
                    st.dataframe(res[0], use_container_width=True, hide_index=True)
            except FitLifeDBError as e:
                render_db_error(e)

    render_view_footer(["v_UV_HLV_LichDay", "usp_TV2_ChuyenTrangThaiPT"])


def _page_danhgia(cfg: DBConfig, ma_hlv: int) -> None:
    try:
        df_dg = query_df(
            cfg,
            "SELECT * FROM dbo.v_UV_HLV_DanhGiaCuaToi WHERE MaNVHLV = ? ORDER BY ThoiDiemDG DESC;",
            (ma_hlv,),
            as_user=USER,
        )
        if not df_dg.empty:
            r0 = df_dg.iloc[0]
            with st.container(border=True):
                render_panel_header("Tổng hợp đánh giá cá nhân (RB-81)", sql_ref="dbo.v_UV_HLV_DanhGiaCuaToi")
                m1, m2, m3 = st.columns(3)
                m1.metric("Số lượt đánh giá", int(r0["TongSoDanhGia"]))
                diem_txt = (
                    f"{float(r0['DiemTrungBinhHLV']):.2f} / 5"
                    if pd.notna(r0["DiemTrungBinhHLV"])
                    else "Chưa có đánh giá"
                )
                m2.metric("Điểm trung bình", diem_txt)
                m3.metric("Trạng thái", str(r0["TrangThaiDanhGia"]))

            with st.container(border=True):
                render_panel_header("Chi tiết nhận xét từ hội viên", sql_ref="dbo.v_UV_HLV_DanhGiaCuaToi")
                df_has = df_dg[df_dg["SoSao"].notna()][
                    ["MaLichPT", "BatDau", "TenCN", "TenHoiVien", "SoSao", "NhanXet", "ThoiDiemDG"]
                ]
                if not df_has.empty:
                    st.dataframe(df_has, use_container_width=True, hide_index=True)
                else:
                    st.info("Chưa có đánh giá nào cho HLV này.")
    except FitLifeDBError as e:
        render_db_error(e)

    render_view_footer(["v_UV_HLV_DanhGiaCuaToi"])
