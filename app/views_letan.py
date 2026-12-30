"""Các màn hình nghiệp vụ của Lễ tân (rl_LeTan / u_test_letan)."""
from __future__ import annotations

import datetime as dt
import json

import pandas as pd
import streamlit as st

from components import (
    fmt_vnd,
    id_input_with_regen,
    render_db_error,
    render_panel_header,
    render_rbac_probe_panel,
    render_view_footer,
)
from db import DBConfig, FitLifeDBError, exec_proc_multi, query_df

USER = "u_test_letan"
ROLE = "rl_LeTan"

MODULES = [
    "Hồ sơ hội viên",
    "Hóa đơn & Thu tiền",
    "Check-in / Check-out",
    "Quản lý lịch PT",
    "Tồn kho & Phân quyền",
]


def _load_branches(cfg: DBConfig) -> pd.DataFrame:
    return query_df(
        cfg,
        "SELECT DISTINCT MaCN, TenCN, GioHoatDong, SucChua FROM dbo.v_UV_DanhMuc_DichVuGoi ORDER BY MaCN;",
        as_user=USER,
    )


def render(cfg: DBConfig, default_ref_dt: dt.datetime, module: str) -> None:
    if module == MODULES[0]:
        _page_hoivien(cfg, default_ref_dt)
    elif module == MODULES[1]:
        _page_hoadon(cfg, default_ref_dt)
    elif module == MODULES[2]:
        _page_checkin(cfg, default_ref_dt)
    elif module == MODULES[3]:
        _page_lichpt(cfg, default_ref_dt)
    else:
        _page_tonkho_rbac(cfg)


def _page_hoivien(cfg: DBConfig, default_ref_dt: dt.datetime) -> None:
    col_left, col_right = st.columns([7, 4], gap="small")

    with col_left:
        with st.container(border=True):
            render_panel_header(
                "Tra cứu nhanh theo CCCD & Quyền gói hiệu lực",
                sql_ref="dbo.usp_TV2_TraCuuHoiVien",
            )
            with st.form("form_letan_tracuu"):
                c1, c2, c3 = st.columns([2, 2, 1], vertical_alignment="bottom")
                cccd_q = c1.text_input("Số CCCD (12 chữ số)", value="000000000003")
                luc_q = c2.text_input(
                    "Mốc kiểm tra hiệu lực",
                    value=default_ref_dt.strftime("%Y-%m-%dT%H:%M:%S+07:00"),
                )
                submitted_tc = c3.form_submit_button("Tìm kiếm", type="primary", use_container_width=True)
            if submitted_tc:
                try:
                    rs_list = exec_proc_multi(
                        cfg,
                        "EXEC dbo.usp_TV2_TraCuuHoiVien @CCCD = ?, @Luc = ?;",
                        (cccd_q.strip(), luc_q.strip()),
                        as_user=USER,
                    )
                    if rs_list and not rs_list[0].empty:
                        st.markdown("**Thông tin hồ sơ:**")
                        st.dataframe(rs_list[0], use_container_width=True, hide_index=True)
                        st.markdown("**Danh sách gói còn hiệu lực:**")
                        if len(rs_list) > 1 and not rs_list[1].empty:
                            st.dataframe(rs_list[1], use_container_width=True, hide_index=True)
                        else:
                            st.info("Không có gói còn hiệu lực tại thời điểm tra cứu.")
                    else:
                        st.info(f"Không tìm thấy hội viên có CCCD {cccd_q}.")
                except FitLifeDBError as e:
                    render_db_error(e)

        with st.container(border=True):
            render_panel_header(
                "Danh sách hồ sơ hội viên toàn hệ thống",
                sql_ref="dbo.v_UV_LeTan_HoiVien",
            )
            kw = st.text_input(
                "Lọc nhanh (Họ tên / CCCD / Số điện thoại)",
                placeholder="Nhập từ khóa cần lọc...",
                key="lt_hv_kw",
            )
            try:
                sql_hv = (
                    "SELECT TOP (500) MaHV, CCCD, HoTen, SoDT, GioiTinh, NgaySinh, NgayDangKy, "
                    "HangHienTai, TongDiemLoyalty FROM dbo.v_UV_LeTan_HoiVien "
                )
                params_hv = ()
                if kw.strip():
                    sql_hv += "WHERE HoTen LIKE ? OR CCCD LIKE ? OR SoDT LIKE ? "
                    like = f"%{kw.strip()}%"
                    params_hv = (like, like, like)
                sql_hv += "ORDER BY MaHV DESC;"
                df_hv = query_df(cfg, sql_hv, params_hv, as_user=USER)
                st.dataframe(df_hv, use_container_width=True, hide_index=True, height=340)
            except FitLifeDBError as e:
                render_db_error(e)

    with col_right:
        with st.container(border=True):
            render_panel_header(
                "Đăng ký hội viên mới",
                sql_ref="dbo.usp_TV2_DangKyHoiVien",
                note="Tự động khởi tạo kỳ hạng SILVER qua trigger TR_RB_DangKy.",
            )
            ma_hv = id_input_with_regen("Mã hội viên (MaHV)", "lt_new_mahv")
            with st.form("form_letan_dangky"):
                cccd_new = st.text_input("CCCD (12 chữ số)", value="079206009901")
                hoten_new = st.text_input("Họ và tên", value="Nguyễn Minh Khang")
                c_sd, c_gt = st.columns([2, 1])
                sdt_new = c_sd.text_input("Số điện thoại", value="0909123456")
                gt_new = c_gt.selectbox("Giới tính", ["Nam", "Nữ"])
                email_new = st.text_input("Email", value="khang.nm@example.test")
                c_ns, c_dk = st.columns(2)
                ngay_sinh = c_ns.date_input("Ngày sinh", value=dt.date(2000, 5, 15))
                ngay_dk = c_dk.date_input("Ngày đăng ký", value=default_ref_dt.date())
                submit_dk = st.form_submit_button("Lưu hồ sơ mới", type="primary", use_container_width=True)
            if submit_dk:
                try:
                    res = exec_proc_multi(
                        cfg,
                        """
                        EXEC dbo.usp_TV2_DangKyHoiVien
                            @MaHV = ?, @CCCD = ?, @HoTen = ?, @SoDT = ?,
                            @NgaySinh = ?, @NgayDangKy = ?, @Email = ?, @GioiTinh = ?;
                        """,
                        (
                            ma_hv,
                            cccd_new.strip(),
                            hoten_new.strip(),
                            sdt_new.strip(),
                            ngay_sinh.isoformat(),
                            ngay_dk.isoformat(),
                            email_new.strip() or None,
                            gt_new,
                        ),
                        as_user=USER,
                    )
                    st.success(f"Đã tạo hồ sơ MaHV = {ma_hv} và mở kỳ hạng SILVER.")
                    if res:
                        st.dataframe(res[0], use_container_width=True, hide_index=True)
                except FitLifeDBError as e:
                    render_db_error(e)

    render_view_footer(["v_UV_LeTan_HoiVien", "usp_TV2_TraCuuHoiVien", "usp_TV2_DangKyHoiVien"])


def _page_hoadon(cfg: DBConfig, default_ref_dt: dt.datetime) -> None:
    try:
        df_cn = _load_branches(cfg)
        cn_map = {f"{r.MaCN} - {r.TenCN}": int(r.MaCN) for r in df_cn.itertuples()}
    except FitLifeDBError as e:
        render_db_error(e)
        cn_map = {"1 - FitLife Quận 1": 1}

    col_inv, col_pay = st.columns(2, gap="small")
    with col_inv:
        with st.container(border=True):
            render_panel_header(
                "Lập hóa đơn mới (Chờ thanh toán)",
                sql_ref="dbo.usp_TV2_LapHoaDon",
                note="Đơn giá tự động tra từ bảng giá hiện hành tại chi nhánh (RB-07).",
            )
            ma_hd = id_input_with_regen("Mã hóa đơn (MaHD)", "lt_new_mahd")
            sel_cn_label = st.selectbox("Chi nhánh lập hóa đơn", list(cn_map.keys()), key="lt_inv_cn")
            sel_cn = cn_map[sel_cn_label]

            try:
                df_goi_dm = query_df(
                    cfg,
                    "SELECT MaGoi, TenGoi, TenDV, Gia FROM dbo.v_UV_DanhMuc_DichVuGoi "
                    "WHERE MaCN = ? AND TrangThaiCungCap = N'DANG_CUNG_CAP' AND MaGoi IS NOT NULL ORDER BY MaGoi;",
                    (sel_cn,),
                    as_user=USER,
                )
                df_sp_dm = query_df(
                    cfg,
                    "SELECT MaSP, TenSP, Gia, SoLuongTon FROM dbo.v_UV_LeTan_TonKhoGiaBan "
                    "WHERE MaCN = ? AND TrangThaiSP = N'DANG_KINH_DOANH' ORDER BY MaSP;",
                    (sel_cn,),
                    as_user=USER,
                )
            except FitLifeDBError as e:
                render_db_error(e)
                df_goi_dm, df_sp_dm = pd.DataFrame(), pd.DataFrame()

            with st.form("form_letan_laphd"):
                c1, c2 = st.columns(2)
                hv_hd = c1.number_input("Mã hội viên (MaHV)", min_value=1, value=1, step=1)
                nv_hd = c2.number_input("Mã NV lập (MaNVLap)", min_value=1, value=sel_cn * 100, step=1)
                ngay_lap_str = st.text_input(
                    "Thời điểm lập (ISO +07:00)",
                    value=default_ref_dt.strftime("%Y-%m-%dT%H:%M:%S+07:00"),
                )
                loai_dong = st.radio("Loại dòng hàng", ["Gói dịch vụ", "Sản phẩm"], horizontal=True)
                if loai_dong == "Gói dịch vụ" and not df_goi_dm.empty:
                    goi_opts = {
                        f"{r.MaGoi} - {r.TenGoi} ({fmt_vnd(r.Gia)})": int(r.MaGoi)
                        for r in df_goi_dm.itertuples()
                    }
                    chon_goi = st.selectbox("Chọn gói dịch vụ", list(goi_opts.keys()))
                    ma_goi_val, ma_sp_val = goi_opts[chon_goi], None
                    ngay_bd_yc = st.date_input("Ngày bắt đầu hiệu lực (RB-12)", value=default_ref_dt.date())
                elif loai_dong == "Sản phẩm" and not df_sp_dm.empty:
                    sp_opts = {
                        f"{r.MaSP} - {r.TenSP} ({fmt_vnd(r.Gia)} | Tồn: {r.SoLuongTon})": int(r.MaSP)
                        for r in df_sp_dm.itertuples()
                    }
                    chon_sp = st.selectbox("Chọn sản phẩm", list(sp_opts.keys()))
                    ma_goi_val, ma_sp_val = None, sp_opts[chon_sp]
                    ngay_bd_yc = None
                else:
                    ma_goi_val, ma_sp_val, ngay_bd_yc = 1, None, default_ref_dt.date()

                c3, c4 = st.columns(2)
                so_luong = c3.number_input("Số lượng", min_value=1, value=1, step=1)
                giam_gia = c4.number_input("Giảm giá (VND)", min_value=0, value=0, step=5000)
                submit_hd = st.form_submit_button("Tạo hóa đơn", type="primary", use_container_width=True)

            if submit_hd:
                dong_json = json.dumps(
                    [
                        {
                            "SoDong": 1,
                            "MaGoi": ma_goi_val,
                            "MaSP": ma_sp_val,
                            "SoLuong": int(so_luong),
                            "NgayBatDauYeuCau": ngay_bd_yc.isoformat() if ngay_bd_yc else None,
                        }
                    ],
                    ensure_ascii=False,
                )
                try:
                    res = exec_proc_multi(
                        cfg,
                        """
                        EXEC dbo.usp_TV2_LapHoaDon
                            @MaHD = ?, @MaHV = ?, @MaCN = ?, @MaNVLap = ?,
                            @NgayLap = ?, @DongHang = ?, @GiamGia = ?;
                        """,
                        (ma_hd, int(hv_hd), sel_cn, int(nv_hd), ngay_lap_str.strip(), dong_json, float(giam_gia)),
                        as_user=USER,
                    )
                    st.success(f"Đã lập hóa đơn MaHD = {ma_hd} (CHO_THANH_TOAN).")
                    if res:
                        st.dataframe(res[0], use_container_width=True, hide_index=True)
                except FitLifeDBError as e:
                    render_db_error(e)

    with col_pay:
        with st.container(border=True):
            render_panel_header(
                "Xác nhận thanh toán hóa đơn",
                sql_ref="dbo.usp_TV2_XacNhanThanhToan",
                note="Chốt thu nguyên tử: tự cấp gói / trừ tồn kho / cộng điểm Loyalty / xét hạng.",
            )
            try:
                df_hd_cho = query_df(
                    cfg,
                    "SELECT TOP (30) MaHD, MaHV, TenHoiVien, TenCN, NgayLap, TongTruocGiam, GiamGia, ThucTra "
                    "FROM dbo.v_UV_LeTan_HoaDon WHERE TrangThaiHD = N'CHO_THANH_TOAN' ORDER BY MaHD DESC;",
                    as_user=USER,
                )
            except FitLifeDBError as e:
                render_db_error(e)
                df_hd_cho = pd.DataFrame()

            ma_gd = id_input_with_regen("Mã giao dịch (MaGD)", "lt_new_magd")
            with st.form("form_letan_thanhtoan"):
                if not df_hd_cho.empty:
                    hd_opts = {
                        f"HD #{r.MaHD} | HV {r.MaHV} ({r.TenHoiVien}) | {fmt_vnd(r.ThucTra)}": (
                            int(r.MaHD),
                            float(r.ThucTra),
                        )
                        for r in df_hd_cho.itertuples()
                    }
                    chon_hd_lbl = st.selectbox("Chọn hóa đơn chờ thu", list(hd_opts.keys()))
                    default_hd_id, default_amount = hd_opts[chon_hd_lbl]
                else:
                    default_hd_id, default_amount = 1, 100000.0

                c1, c2 = st.columns(2)
                pay_mahd = c1.number_input("Mã hóa đơn (MaHD)", min_value=1, value=default_hd_id, step=1)
                pay_sotien = c2.number_input("Số tiền thực thu", min_value=0.0, value=default_amount, step=10000.0)
                c3, c4 = st.columns(2)
                hinh_thuc = c3.selectbox("Hình thức thu", ["TIEN_MAT", "VNPAY", "THE"])
                ma_tc = c4.text_input("Mã tham chiếu", value=f"REF-{ma_gd}")
                tt_luc = st.text_input(
                    "Thời điểm thanh toán (>= NgayLap)",
                    value=(default_ref_dt + dt.timedelta(minutes=5)).strftime("%Y-%m-%dT%H:%M:%S+07:00"),
                )
                submit_pay = st.form_submit_button("Xác nhận đã thu tiền", type="primary", use_container_width=True)

            if submit_pay:
                try:
                    res = exec_proc_multi(
                        cfg,
                        """
                        EXEC dbo.usp_TV2_XacNhanThanhToan
                            @MaHD = ?, @MaGD = ?, @HinhThuc = ?, @SoTien = ?,
                            @ThanhToanLuc = ?, @MaThamChieu = ?;
                        """,
                        (int(pay_mahd), ma_gd, hinh_thuc, float(pay_sotien), tt_luc.strip(), ma_tc.strip() or None),
                        as_user=USER,
                    )
                    st.success(f"Đã chốt thanh toán hóa đơn MaHD = {pay_mahd}.")
                    if res:
                        st.dataframe(res[0], use_container_width=True, hide_index=True)
                except FitLifeDBError as e:
                    render_db_error(e)

    with st.container(border=True):
        render_panel_header("Danh sách hóa đơn gần nhất", sql_ref="dbo.v_UV_LeTan_HoaDon")
        try:
            df_hd_all = query_df(
                cfg,
                "SELECT TOP (30) MaHD, MaHV, TenHoiVien, TenCN, TrangThaiHD, TongTruocGiam, "
                "GiamGia, ThucTra, NgayLap, ThanhToanLuc FROM dbo.v_UV_LeTan_HoaDon ORDER BY MaHD DESC;",
                as_user=USER,
            )
            st.dataframe(df_hd_all, use_container_width=True, hide_index=True, height=280)
        except FitLifeDBError as e:
            render_db_error(e)

    render_view_footer(
        ["v_UV_DanhMuc_DichVuGoi", "v_UV_LeTan_TonKhoGiaBan", "v_UV_LeTan_HoaDon", "usp_TV2_LapHoaDon", "usp_TV2_XacNhanThanhToan"]
    )


def _page_checkin(cfg: DBConfig, default_ref_dt: dt.datetime) -> None:
    with st.container(border=True):
        render_panel_header(
            "Danh sách hội viên đang hiện diện (chưa Check-out)",
            sql_ref="dbo.v_UV_LeTan_CheckInDangMo",
        )
        try:
            df_open = query_df(
                cfg,
                "SELECT * FROM dbo.v_UV_LeTan_CheckInDangMo ORDER BY GioVao DESC;",
                as_user=USER,
            )
            st.dataframe(df_open, use_container_width=True, hide_index=True, height=210)
        except FitLifeDBError as e:
            render_db_error(e)
            df_open = pd.DataFrame()

    c_in, c_out = st.columns(2, gap="small")
    with c_in:
        with st.container(border=True):
            render_panel_header("Ghi nhận Check-in", sql_ref="dbo.usp_TV2_CheckIn")
            ma_ci = id_input_with_regen("Mã lượt Check-in (MaCheckIn)", "lt_new_maci")
            with st.form("form_letan_checkin"):
                r1, r2 = st.columns(2)
                ci_hv = r1.number_input("Mã hội viên (MaHV)", min_value=1, value=1, step=1)
                ci_cn = r2.number_input("Mã chi nhánh (MaCN)", min_value=1, max_value=12, value=1, step=1)
                r3, r4 = st.columns(2)
                ci_gio = r3.text_input("Giờ vào (ISO +07:00)", value=default_ref_dt.strftime("%Y-%m-%dT%H:%M:%S+07:00"))
                ci_tb = r4.text_input("Thiết bị / Cửa kiểm soát", value="QR-APP-01")
                ci_loai = st.radio("Hình thức vào tập", ["Tập tự do (MaGoiMua)", "Lịch PT (MaLichPT)"], horizontal=True)
                ci_ref = st.number_input("Mã gói đã mua hoặc Mã lịch PT", min_value=1, value=1, step=1)
                submit_ci = st.form_submit_button("Ghi nhận vào tập", type="primary", use_container_width=True)
            if submit_ci:
                goi_arg = int(ci_ref) if "Tập tự do" in ci_loai else None
                pt_arg = int(ci_ref) if "Lịch PT" in ci_loai else None
                try:
                    res = exec_proc_multi(
                        cfg,
                        """
                        EXEC dbo.usp_TV2_CheckIn
                            @MaCheckIn = ?, @MaHV = ?, @MaCN = ?, @GioVao = ?,
                            @ThietBi = ?, @MaGoiMua = ?, @MaLichPT = ?;
                        """,
                        (ma_ci, int(ci_hv), int(ci_cn), ci_gio.strip(), ci_tb.strip(), goi_arg, pt_arg),
                        as_user=USER,
                    )
                    st.success(f"Đã ghi nhận Check-in MaCheckIn = {ma_ci}.")
                    if res:
                        st.dataframe(res[0], use_container_width=True, hide_index=True)
                except FitLifeDBError as e:
                    render_db_error(e)

    with c_out:
        with st.container(border=True):
            render_panel_header("Ghi nhận Check-out", sql_ref="dbo.usp_TV2_CheckOut")
            with st.form("form_letan_checkout"):
                if not df_open.empty:
                    open_opts = {
                        f"CI #{r.MaCheckIn} | HV {r.MaHV} ({r.TenHoiVien}) | CN {r.MaCN}": (
                            int(r.MaCheckIn),
                            int(r.MaHV),
                            int(r.MaCN),
                        )
                        for r in df_open.itertuples()
                    }
                    sel_open = st.selectbox("Chọn lượt đang mở", list(open_opts.keys()))
                    co_ci_def, co_hv_def, co_cn_def = open_opts[sel_open]
                else:
                    co_ci_def, co_hv_def, co_cn_def = 1, 1, 1
                c1, c2, c3 = st.columns(3)
                co_ci = c1.number_input("MaCheckIn", min_value=1, value=co_ci_def, step=1)
                co_hv = c2.number_input("MaHV", min_value=1, value=co_hv_def, step=1)
                co_cn = c3.number_input("MaCN", min_value=1, max_value=12, value=co_cn_def, step=1)
                co_ra = st.text_input(
                    "Giờ ra (>= Giờ vào)",
                    value=(default_ref_dt + dt.timedelta(hours=1)).strftime("%Y-%m-%dT%H:%M:%S+07:00"),
                )
                submit_co = st.form_submit_button("Kết thúc lượt tập", type="primary", use_container_width=True)
            if submit_co:
                try:
                    res = exec_proc_multi(
                        cfg,
                        "EXEC dbo.usp_TV2_CheckOut @MaCheckIn = ?, @MaHV = ?, @MaCN = ?, @GioRa = ?;",
                        (int(co_ci), int(co_hv), int(co_cn), co_ra.strip()),
                        as_user=USER,
                    )
                    st.success(f"Đã Check-out lượt MaCheckIn = {co_ci}.")
                    if res:
                        st.dataframe(res[0], use_container_width=True, hide_index=True)
                except FitLifeDBError as e:
                    render_db_error(e)

    with st.expander("Nghiệp vụ bổ trợ: Hiệu chỉnh giờ vào/ra (QT-04) & Tra cứu MaGoiMua"):
        ex1, ex2 = st.columns(2, gap="small")
        with ex1:
            st.markdown("**Hiệu chỉnh Check-in (`usp_HieuChinhCheckIn`)**")
            with st.form("form_letan_hieuchinh"):
                hc1, hc2 = st.columns(2)
                hc_ci = hc1.number_input("MaCheckIn", min_value=1, value=101, step=1)
                hc_nv = hc2.number_input("MaNVSua", min_value=1, value=100, step=1)
                hc3, hc4 = st.columns(2)
                hc_vao = hc3.text_input("Giờ vào đúng", value="2025-12-15T17:30:00+07:00")
                hc_ra = hc4.text_input("Giờ ra đúng", value="2025-12-15T18:40:00+07:00")
                hc_ld = st.text_input("Lý do hiệu chỉnh", value="Đối chiếu cửa quét QR, chỉnh lại giờ ra.")
                sub_hc = st.form_submit_button("Lưu hiệu chỉnh")
            if sub_hc:
                try:
                    exec_proc_multi(
                        cfg,
                        "EXEC dbo.usp_HieuChinhCheckIn @MaCheckIn=?, @GioVao=?, @GioRa=?, @MaNVSua=?, @LyDo=?;",
                        (int(hc_ci), hc_vao.strip(), hc_ra.strip(), int(hc_nv), hc_ld.strip()),
                        as_user=USER,
                    )
                    st.success(f"Đã hiệu chỉnh lượt MaCheckIn = {hc_ci} và ghi nhật ký.")
                except FitLifeDBError as e:
                    render_db_error(e)

        with ex2:
            st.markdown("**Tra cứu gói còn hiệu lực (`v_UV_LeTan_GoiHieuLuc`)**")
            hv_filter_g = st.number_input("Lọc theo MaHV (0 = top 30)", min_value=0, value=1, step=1, key="lt_goi_hv")
            try:
                if hv_filter_g > 0:
                    df_goi_lt = query_df(
                        cfg,
                        "SELECT MaGoiMua, MaHV, TenHoiVien, TenGoi, NhomSuDung, BatDauHL, HetHL, "
                        "SoLuotMua, SoLuotCon FROM dbo.v_UV_LeTan_GoiHieuLuc WHERE MaHV = ? ORDER BY MaGoiMua DESC;",
                        (int(hv_filter_g),),
                        as_user=USER,
                    )
                else:
                    df_goi_lt = query_df(
                        cfg,
                        "SELECT TOP (30) MaGoiMua, MaHV, TenHoiVien, TenGoi, NhomSuDung, BatDauHL, HetHL, "
                        "SoLuotMua, SoLuotCon FROM dbo.v_UV_LeTan_GoiHieuLuc ORDER BY MaGoiMua DESC;",
                        as_user=USER,
                    )
                st.dataframe(df_goi_lt, use_container_width=True, hide_index=True, height=210)
            except FitLifeDBError as e:
                render_db_error(e)

    render_view_footer(
        ["v_UV_LeTan_CheckInDangMo", "v_UV_LeTan_GoiHieuLuc", "usp_TV2_CheckIn", "usp_TV2_CheckOut", "usp_HieuChinhCheckIn"]
    )


def _page_lichpt(cfg: DBConfig, default_ref_dt: dt.datetime) -> None:
    c_book, c_stat = st.columns(2, gap="small")
    with c_book:
        with st.container(border=True):
            render_panel_header(
                "Đặt lịch huấn luyện cá nhân (PT)",
                sql_ref="dbo.usp_TV2_DatLichPT",
            )
            ma_pt = id_input_with_regen("Mã lịch PT (MaLichPT)", "lt_new_mapt")
            with st.form("form_letan_datpt"):
                c1, c2 = st.columns(2)
                pt_hv = c1.number_input("Mã hội viên (MaHV)", min_value=1, value=3, step=1)
                pt_goi = c2.number_input("Mã gói PT (MaGoiMua)", min_value=1, value=4, step=1)
                c3, c4 = st.columns(2)
                pt_hlv = c3.number_input("Mã HLV (MaNVHLV)", min_value=1, value=101, step=1)
                pt_cn = c4.number_input("Chi nhánh (MaCN)", min_value=1, max_value=12, value=1, step=1)
                c5, c6 = st.columns(2)
                pt_bd = c5.text_input("Bắt đầu (ISO +07:00)", value="2025-12-18T08:00:00+07:00")
                pt_kt = c6.text_input("Kết thúc (ISO +07:00)", value="2025-12-18T09:00:00+07:00")
                submit_pt = st.form_submit_button("Lưu lịch PT", type="primary", use_container_width=True)
            if submit_pt:
                try:
                    res = exec_proc_multi(
                        cfg,
                        """
                        EXEC dbo.usp_TV2_DatLichPT
                            @MaLichPT = ?, @MaHV = ?, @MaGoiMua = ?, @MaNVHLV = ?,
                            @MaCN = ?, @BatDau = ?, @KetThuc = ?;
                        """,
                        (ma_pt, int(pt_hv), int(pt_goi), int(pt_hlv), int(pt_cn), pt_bd.strip(), pt_kt.strip()),
                        as_user=USER,
                    )
                    st.success(f"Đã đặt lịch MaLichPT = {ma_pt} (giữ trước 1 buổi theo AS-02).")
                    if res:
                        st.dataframe(res[0], use_container_width=True, hide_index=True)
                except FitLifeDBError as e:
                    render_db_error(e)

    with c_stat:
        with st.container(border=True):
            render_panel_header(
                "Chuyển trạng thái lịch PT",
                sql_ref="dbo.usp_TV2_ChuyenTrangThaiPT",
                note="Chỉ lịch DA_DAT mới được chuyển sang DA_HUY hoặc HOAN_THANH (RB-35).",
            )
            with st.form("form_letan_ttpt"):
                st_mapt = st.number_input("Mã lịch PT (MaLichPT)", min_value=1, value=123, step=1)
                st_mahv = st.number_input("Mã hội viên sở hữu (MaHV)", min_value=1, value=12, step=1)
                st_tt = st.selectbox("Trạng thái cập nhật", ["DA_HUY", "HOAN_THANH"])
                submit_st = st.form_submit_button("Cập nhật trạng thái", type="primary", use_container_width=True)
            if submit_st:
                try:
                    res = exec_proc_multi(
                        cfg,
                        "EXEC dbo.usp_TV2_ChuyenTrangThaiPT @MaLichPT = ?, @MaHV = ?, @TrangThai = ?;",
                        (int(st_mapt), int(st_mahv), st_tt),
                        as_user=USER,
                    )
                    st.success(f"Đã chuyển MaLichPT = {st_mapt} sang trạng thái {st_tt}.")
                    if res:
                        st.dataframe(res[0], use_container_width=True, hide_index=True)
                except FitLifeDBError as e:
                    render_db_error(e)

    with st.container(border=True):
        render_panel_header("Danh sách lịch PT", sql_ref="dbo.v_UV_LeTan_LichPT")
        tt_filter = st.selectbox(
            "Lọc theo trạng thái", ["Tất cả", "DA_DAT", "HOAN_THANH", "DA_HUY"], key="lt_pt_flt"
        )
        try:
            sql_pt = "SELECT TOP (50) * FROM dbo.v_UV_LeTan_LichPT "
            p_pt = ()
            if tt_filter != "Tất cả":
                sql_pt += "WHERE TrangThaiPT = ? "
                p_pt = (tt_filter,)
            sql_pt += "ORDER BY BatDau DESC;"
            st.dataframe(query_df(cfg, sql_pt, p_pt, as_user=USER), use_container_width=True, hide_index=True, height=300)
        except FitLifeDBError as e:
            render_db_error(e)

    render_view_footer(["v_UV_LeTan_LichPT", "usp_TV2_DatLichPT", "usp_TV2_ChuyenTrangThaiPT"])


def _page_tonkho_rbac(cfg: DBConfig) -> None:
    with st.container(border=True):
        render_panel_header("Bảng giá & Tồn kho sản phẩm theo chi nhánh", sql_ref="dbo.v_UV_LeTan_TonKhoGiaBan")
        try:
            df_tk = query_df(
                cfg,
                "SELECT MaCN, TenCN, MaSP, TenSP, LoaiSP, Gia, TrangThaiSP, SoLuongTon, CapNhatLuc "
                "FROM dbo.v_UV_LeTan_TonKhoGiaBan ORDER BY MaCN, MaSP;",
                as_user=USER,
            )
            st.dataframe(df_tk, use_container_width=True, hide_index=True, height=280)
        except FitLifeDBError as e:
            render_db_error(e)

    render_rbac_probe_panel(
        cfg,
        as_user=USER,
        role_name=ROLE,
        probes=[
            ("Đọc trực tiếp bảng nhạy cảm LICH_SU_LUONG", "DENY (Msg 229)", "SELECT TOP (5) * FROM dbo.LICH_SU_LUONG;"),
            ("Xem báo cáo doanh thu Quản lý (v_UV_QuanLy_DoanhThuThang)", "DENY (Msg 229)", "SELECT TOP (5) * FROM dbo.v_UV_QuanLy_DoanhThuThang;"),
            ("Xóa trực tiếp bảng gốc HOI_VIEN", "DENY (Msg 229)", "DELETE FROM dbo.HOI_VIEN WHERE MaHV = -1;"),
            ("Gọi thủ tục kiểm kê tồn kho (usp_KiemKeTon)", "DENY (Msg 229)", "EXEC dbo.usp_KiemKeTon @MaCN = 1, @MaSP = 1, @TonThucTe = 100;"),
        ],
    )
    render_view_footer(["v_UV_LeTan_TonKhoGiaBan", "RBAC: rl_LeTan"])

