import os
import pandas as pd
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.ticker as mticker

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
BENCH_DIR = os.path.join(ROOT, "results", "benchmark")
DIAG_DIR = os.path.join(ROOT, "docs", "diagrams")
os.makedirs(DIAG_DIR, exist_ok=True)

plt.rcParams["font.family"] = "DejaVu Sans"
plt.rcParams["axes.edgecolor"] = "#CBD5E1"
plt.rcParams["axes.linewidth"] = 0.8
plt.rcParams["grid.color"] = "#E2E8F0"
plt.rcParams["grid.linestyle"] = "--"
plt.rcParams["grid.linewidth"] = 0.6

COLOR_PA0 = "#DC2626"  # Red
COLOR_PA1 = "#2563EB"  # Blue
COLOR_PA2 = "#059669"  # Emerald
COLOR_ACCENT = "#D97706"  # Amber

SCALES = ["SMALL", "MEDIUM", "LARGE"]
PLANS = ["PA0", "PA1", "PA2"]
CORE_TXS = ["T01", "T02", "T03", "T04", "T05", "T06", "T07", "T08"]
TX_LABELS = {
    "T01": "T01\nTra cứu HV",
    "T02": "T02\nĐăng ký HV",
    "T03": "T03\nLập HĐ",
    "T04": "T04\nThanh toán",
    "T05": "T05\nĐặt lịch PT",
    "T06": "T06\nCheck-in",
    "T07": "T07\nCheck-out",
    "T08": "T08\nDoanh thu",
    "T08b": "T08b\nExtract DT",
    "W_REFRESH": "W_REFRESH\nLàm mới DT",
}

df_m = pd.read_csv(os.path.join(BENCH_DIR, "w4_measurements.csv"))
df_st = pd.read_csv(os.path.join(BENCH_DIR, "w4_storage.csv"))
df_seed = pd.read_csv(os.path.join(BENCH_DIR, "w4_seed_verification.csv"))
df_plan = pd.read_csv(os.path.join(BENCH_DIR, "w4_plan_summary.csv"))

# 1. Aggregated summary per Scale x Plan x Transaction
agg = (
    df_m.groupby(["Scale", "Plan", "Transaction"], as_index=False)
    .agg(
        AvgLogicalReads=("LogicalReads", "mean"),
        MinLogicalReads=("LogicalReads", "min"),
        MaxLogicalReads=("LogicalReads", "max"),
        AvgPhysicalReads=("PhysicalReads", "mean"),
        AvgScanCount=("ScanCount", "mean"),
        AvgWorkloadMs=("WorkloadMs", "mean"),
        MedianWorkloadMs=("WorkloadMs", "median"),
        MinWorkloadMs=("WorkloadMs", "min"),
        MaxWorkloadMs=("WorkloadMs", "max"),
        AvgClientMs=("ClientTotalMs", "mean"),
    )
)

# Attach % delta vs PA0 (for T08b compare against T08 PA0)
pa0_lookup = agg[agg["Plan"] == "PA0"].set_index(["Scale", "Transaction"])

def pct_vs_pa0(row, col):
    ref_tx = "T08" if row["Transaction"] == "T08b" else row["Transaction"]
    if (row["Scale"], ref_tx) not in pa0_lookup.index:
        return np.nan
    base = pa0_lookup.loc[(row["Scale"], ref_tx), col]
    if base == 0:
        return np.nan
    return round((row[col] - base) / base * 100.0, 2)

agg["ReadsDeltaVsPA0Pct"] = agg.apply(lambda r: pct_vs_pa0(r, "AvgLogicalReads"), axis=1)
agg["MsDeltaVsPA0Pct"] = agg.apply(lambda r: pct_vs_pa0(r, "AvgWorkloadMs"), axis=1)
agg["AvgLogicalReads"] = agg["AvgLogicalReads"].round(1)
agg["AvgWorkloadMs"] = agg["AvgWorkloadMs"].round(2)
agg["MedianWorkloadMs"] = agg["MedianWorkloadMs"].round(2)
agg["AvgClientMs"] = agg["AvgClientMs"].round(2)
agg["AvgScanCount"] = agg["AvgScanCount"].round(1)

scale_order = {s: i for i, s in enumerate(SCALES)}
plan_order = {p: i for i, p in enumerate(PLANS)}
tx_order = {t: i for i, t in enumerate(CORE_TXS + ["T08b", "W_REFRESH"])}
agg["_s"] = agg["Scale"].map(scale_order)
agg["_p"] = agg["Plan"].map(plan_order)
agg["_t"] = agg["Transaction"].map(tx_order)
agg = agg.sort_values(["_s", "_p", "_t"]).drop(columns=["_s", "_p", "_t"])
agg.to_csv(os.path.join(BENCH_DIR, "w4_summary.csv"), index=False, encoding="utf-8-sig")

# 2. Storage summary per Scale x Plan
st_sum = (
    df_st.groupby(["Scale", "Plan"], as_index=False)
    .agg(
        TableCount=("TableName", "count"),
        TotalRows=("RowCount", "sum"),
        TotalNCI=("NonclusteredIndexCount", "sum"),
        TotalDataKB=("DataKB", "sum"),
        TotalIndexKB=("IndexKB", "sum"),
        TotalUnusedKB=("UnusedKB", "sum"),
        TotalReservedKB=("ReservedKB", "sum"),
    )
)
st_sum["IndexToDataPct"] = (st_sum["TotalIndexKB"] / st_sum["TotalDataKB"] * 100.0).round(2)
st_pa0 = st_sum[st_sum["Plan"] == "PA0"].set_index("Scale")
st_sum["DeltaReservedKB"] = st_sum.apply(
    lambda r: int(r["TotalReservedKB"] - st_pa0.loc[r["Scale"], "TotalReservedKB"]), axis=1
)
st_sum["DeltaIndexKB"] = st_sum.apply(
    lambda r: int(r["TotalIndexKB"] - st_pa0.loc[r["Scale"], "TotalIndexKB"]), axis=1
)
st_sum["_s"] = st_sum["Scale"].map(scale_order)
st_sum["_p"] = st_sum["Plan"].map(plan_order)
st_sum = st_sum.sort_values(["_s", "_p"]).drop(columns=["_s", "_p"])
st_sum.to_csv(os.path.join(BENCH_DIR, "w4_storage_summary.csv"), index=False, encoding="utf-8-sig")

# Print full diagnostic tables
print("=== SEED SUMMARY ===")
for s in SCALES:
    sub = df_seed[df_seed["Scale"] == s]
    print(f"{s:6s}: tables={len(sub)}, total_rows={sub['ActualRows'].sum():,}, mismatches={(sub['Diff']!=0).sum()}, elapsed_s={sub['SeedTotalMs'].iloc[0]/1000:.2f}")

print("\n=== TOTAL CORE (T01-T08) BY SCALE x PLAN ===")
core = agg[agg["Transaction"].isin(CORE_TXS)]
tot = core.groupby(["Scale", "Plan"], as_index=False).agg(
    TotalReads=("AvgLogicalReads", "sum"),
    TotalMs=("AvgWorkloadMs", "sum"),
)
for s in SCALES:
    sub = tot[tot["Scale"] == s].set_index("Plan")
    r0, r1, r2 = sub.loc["PA0", "TotalReads"], sub.loc["PA1", "TotalReads"], sub.loc["PA2", "TotalReads"]
    t0, t1, t2 = sub.loc["PA0", "TotalMs"], sub.loc["PA1", "TotalMs"], sub.loc["PA2", "TotalMs"]
    print(
        f"{s:6s} | Reads: PA0={r0:,.1f}, PA1={r1:,.1f} ({(r1-r0)/r0*100:+.1f}%), PA2={r2:,.1f} ({(r2-r0)/r0*100:+.1f}%) | "
        f"Ms: PA0={t0:,.2f}, PA1={t1:,.2f} ({(t1-t0)/t0*100:+.1f}%), PA2={t2:,.2f} ({(t2-t0)/t0*100:+.1f}%)"
    )

print("\n=== DETAILED PER TRANSACTION (ALL SCALES) ===")
for s in SCALES:
    print(f"\n--- {s} ---")
    sub = agg[agg["Scale"] == s]
    piv_r = sub.pivot(index="Transaction", columns="Plan", values="AvgLogicalReads")
    piv_t = sub.pivot(index="Transaction", columns="Plan", values="AvgWorkloadMs")
    for tx in CORE_TXS + ["T08b", "W_REFRESH"]:
        if tx not in piv_r.index:
            continue
        r0 = piv_r.loc[tx, "PA0"] if "PA0" in piv_r.columns else np.nan
        r1 = piv_r.loc[tx, "PA1"] if "PA1" in piv_r.columns else np.nan
        r2 = piv_r.loc[tx, "PA2"] if "PA2" in piv_r.columns else np.nan
        t0 = piv_t.loc[tx, "PA0"] if "PA0" in piv_t.columns else np.nan
        t1 = piv_t.loc[tx, "PA1"] if "PA1" in piv_t.columns else np.nan
        t2 = piv_t.loc[tx, "PA2"] if "PA2" in piv_t.columns else np.nan
        print(f"  {tx:9s} | Reads: {r0:10.1f} -> {r1:10.1f} -> {r2:10.1f} | Ms: {t0:9.2f} -> {t1:9.2f} -> {t2:9.2f}")

print("\n=== STORAGE SUMMARY ===")
print(st_sum.to_string(index=False))

print("\n=== TOP 8 TABLES BY RESERVED KB (LARGE PA2) ===")
top_st = df_st[(df_st["Scale"] == "LARGE") & (df_st["Plan"] == "PA2")].sort_values("ReservedKB", ascending=False).head(10)
print(top_st[["TableName", "RowCount", "NonclusteredIndexCount", "DataKB", "IndexKB", "ReservedKB"]].to_string(index=False))

print("\n=== PLAN SUMMARY (LARGE) ===")
pl_l = df_plan[df_plan["Scale"] == "LARGE"]
print(pl_l[["Plan", "Transaction", "PlanStatements", "TotalScanOps", "TotalSeekOps", "TotalLookupOps", "TopCost", "TopRootOp"]].to_string(index=False))

# ============================================================
# CHARTS (300 DPI)
# ============================================================

# Chart 1: Total Logical Reads & Latency Scaling (SMALL / MEDIUM / LARGE)
fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(13, 5.2), dpi=300)
x = np.arange(len(SCALES))
w = 0.25

for idx, (plan, col, lbl) in enumerate([
    ("PA0", COLOR_PA0, "PA0 (Baseline)"),
    ("PA1", COLOR_PA1, "PA1 (10 Index)"),
    ("PA2", COLOR_PA2, "PA2 (Full 06_optimization)"),
]):
    r_vals = [tot[(tot["Scale"] == s) & (tot["Plan"] == plan)]["TotalReads"].iloc[0] / 1000.0 for s in SCALES]
    t_vals = [tot[(tot["Scale"] == s) & (tot["Plan"] == plan)]["TotalMs"].iloc[0] / 1000.0 for s in SCALES]
    b1 = ax1.bar(x + (idx - 1) * w, r_vals, w, label=lbl, color=col, edgecolor="white", linewidth=0.5)
    b2 = ax2.bar(x + (idx - 1) * w, t_vals, w, label=lbl, color=col, edgecolor="white", linewidth=0.5)
    for bar, v in zip(b1, r_vals):
        ax1.text(bar.get_x() + bar.get_width() / 2, v + 90, f"{v:,.0f}k", ha="center", va="bottom", fontsize=7.5, fontweight="bold", color="#1E293B")
    for bar, v in zip(b2, t_vals):
        ax2.text(bar.get_x() + bar.get_width() / 2, v + 0.9, f"{v:.1f}s", ha="center", va="bottom", fontsize=7.5, fontweight="bold", color="#1E293B")

# Annotate % drop PA0 -> PA2
for i, s in enumerate(SCALES):
    sub = tot[tot["Scale"] == s].set_index("Plan")
    r_pct = (sub.loc["PA2", "TotalReads"] - sub.loc["PA0", "TotalReads"]) / sub.loc["PA0", "TotalReads"] * 100
    t_pct = (sub.loc["PA2", "TotalMs"] - sub.loc["PA0", "TotalMs"]) / sub.loc["PA0", "TotalMs"] * 100
    ax1.annotate(f"PA2: {r_pct:.1f}%", xy=(x[i] + w, sub.loc["PA2", "TotalReads"] / 1000.0),
                 xytext=(x[i] + 0.05, sub.loc["PA0", "TotalReads"] / 1000.0 + 480 if i == 2 else sub.loc["PA0", "TotalReads"] / 1000.0 + 380),
                 fontsize=8, fontweight="bold", color="#047857", ha="center",
                 bbox=dict(boxstyle="round,pad=0.25", fc="#ECFDF5", ec="#10B981", lw=0.8))
    ax2.annotate(f"PA2: {t_pct:.1f}%", xy=(x[i] + w, sub.loc["PA2", "TotalMs"] / 1000.0),
                 xytext=(x[i] + 0.05, sub.loc["PA0", "TotalMs"] / 1000.0 + 5.2 if i == 2 else sub.loc["PA0", "TotalMs"] / 1000.0 + 4.2),
                 fontsize=8, fontweight="bold", color="#047857", ha="center",
                 bbox=dict(boxstyle="round,pad=0.25", fc="#ECFDF5", ec="#10B981", lw=0.8))

scale_xlabels = ["SMALL\n(4.157 dòng)", "MEDIUM\n(17.615 dòng)", "LARGE\n(68.077 dòng)"]
ax1.set_title("Tổng Logical Reads (T01–T08) theo 3 quy mô", fontsize=11, fontweight="bold", pad=12, color="#0F172A")
ax1.set_xticks(x)
ax1.set_xticklabels(scale_xlabels, fontsize=9)
ax1.set_ylabel("Tổng Logical Reads (nghìn trang 8KB)", fontsize=9.5)
ax1.set_ylim(0, 5650)
ax1.grid(axis="y")
ax1.legend(frameon=True, fontsize=8.5, loc="upper left")

ax2.set_title("Tổng thời gian phản hồi (T01–T08) theo 3 quy mô", fontsize=11, fontweight="bold", pad=12, color="#0F172A")
ax2.set_xticks(x)
ax2.set_xticklabels(scale_xlabels, fontsize=9)
ax2.set_ylabel("Tổng Workload Time (giây)", fontsize=9.5)
ax2.set_ylim(0, 61)
ax2.grid(axis="y")
ax2.legend(frameon=True, fontsize=8.5, loc="upper left")

fig.suptitle("FitLife Hub – Hiệu năng tổng thể PA0 → PA1 → PA2 khi mở rộng quy mô dữ liệu", fontsize=12.5, fontweight="bold", y=0.99, color="#0F172A")
plt.tight_layout(rect=[0, 0, 1, 0.94])
plt.savefig(os.path.join(DIAG_DIR, "w4_total_io_scaling.png"), dpi=300)
plt.close(fig)

# Chart 2: Logical Reads per transaction on LARGE (PA0 vs PA1 vs PA2)
fig, ax = plt.subplots(figsize=(12.5, 5.6), dpi=300)
sub_l = agg[(agg["Scale"] == "LARGE") & (agg["Transaction"].isin(CORE_TXS))]
x = np.arange(len(CORE_TXS))
w = 0.26

for idx, (plan, col, lbl) in enumerate([
    ("PA0", COLOR_PA0, "PA0 (Baseline)"),
    ("PA1", COLOR_PA1, "PA1 (10 Index)"),
    ("PA2", COLOR_PA2, "PA2 (Full 06_optimization)"),
]):
    vals = [sub_l[(sub_l["Transaction"] == t) & (sub_l["Plan"] == plan)]["AvgLogicalReads"].iloc[0] for t in CORE_TXS]
    bars = ax.bar(x + (idx - 1) * w, vals, w, label=lbl, color=col, edgecolor="white", linewidth=0.5)
    for bar, v in zip(bars, vals):
        label_txt = f"{v/1000:.0f}k" if v >= 10000 else (f"{v/1000:.1f}k" if v >= 1000 else f"{v:.0f}")
        ax.text(bar.get_x() + bar.get_width() / 2, v * 1.12 + 2, label_txt, ha="center", va="bottom", fontsize=7.2, fontweight="bold", rotation=0, color="#1E293B")

ax.set_yscale("log")
ax.set_ylim(5, 6e6)
ax.set_xticks(x)
ax.set_xticklabels([TX_LABELS[t] for t in CORE_TXS], fontsize=8.8)
ax.set_ylabel("Logical Reads trung bình (thang log, trang 8KB)", fontsize=9.5)
ax.set_title("So sánh Logical Reads từng giao tác trên tập LARGE (68.077 dòng) – PA0 vs PA1 vs PA2", fontsize=11.5, fontweight="bold", pad=12, color="#0F172A")
ax.grid(axis="y", which="major")
ax.legend(frameon=True, fontsize=9, loc="upper right")

# Highlight T07 and T08b note
ax.annotate("T07 Check-out:\n777.705 → 14 reads\n(-99,998%)", xy=(6 + w, 14), xytext=(5.55, 650),
            arrowprops=dict(arrowstyle="->", color="#047857", lw=1.2),
            fontsize=8, fontweight="bold", color="#047857", ha="center",
            bbox=dict(boxstyle="round,pad=0.3", fc="#ECFDF5", ec="#10B981", lw=0.9))

plt.tight_layout()
plt.savefig(os.path.join(DIAG_DIR, "w4_large_io_by_tx.png"), dpi=300)
plt.close(fig)

# Chart 3: Response Time (WorkloadMs) per transaction on LARGE
fig, ax = plt.subplots(figsize=(12.5, 5.6), dpi=300)
for idx, (plan, col, lbl) in enumerate([
    ("PA0", COLOR_PA0, "PA0 (Baseline)"),
    ("PA1", COLOR_PA1, "PA1 (10 Index)"),
    ("PA2", COLOR_PA2, "PA2 (Full 06_optimization)"),
]):
    vals = [sub_l[(sub_l["Transaction"] == t) & (sub_l["Plan"] == plan)]["AvgWorkloadMs"].iloc[0] for t in CORE_TXS]
    bars = ax.bar(x + (idx - 1) * w, vals, w, label=lbl, color=col, edgecolor="white", linewidth=0.5)
    for bar, v in zip(bars, vals):
        label_txt = f"{v/1000:.1f}s" if v >= 1000 else (f"{v:.0f}ms" if v >= 10 else f"{v:.1f}ms")
        ax.text(bar.get_x() + bar.get_width() / 2, v * 1.13 + 0.3, label_txt, ha="center", va="bottom", fontsize=7.2, fontweight="bold", color="#1E293B")

ax.set_yscale("log")
ax.set_ylim(0.5, 6e4)
ax.set_xticks(x)
ax.set_xticklabels([TX_LABELS[t] for t in CORE_TXS], fontsize=8.8)
ax.set_ylabel("Thời gian phản hồi trung bình (thang log, ms)", fontsize=9.5)
ax.set_title("So sánh thời gian phản hồi (Response Time) từng giao tác trên tập LARGE – PA0 vs PA1 vs PA2", fontsize=11.5, fontweight="bold", pad=12, color="#0F172A")
ax.grid(axis="y", which="major")
ax.legend(frameon=True, fontsize=9, loc="upper right")

ax.annotate("T02 Đăng ký HV:\n47,5 → 58,1 ms (+22%)\nChi phí ghi chỉ mục", xy=(1 + w, 58.1), xytext=(1.1, 1400),
            arrowprops=dict(arrowstyle="->", color="#B45309", lw=1.2),
            fontsize=8, fontweight="bold", color="#92400E", ha="center",
            bbox=dict(boxstyle="round,pad=0.3", fc="#FFFBEB", ec="#F59E0B", lw=0.9))

ax.annotate("T07 Check-out:\n8.405 → 1,68 ms\n(nhanh hơn 5.003×)", xy=(6 + w, 1.68), xytext=(5.65, 55),
            arrowprops=dict(arrowstyle="->", color="#047857", lw=1.2),
            fontsize=8, fontweight="bold", color="#047857", ha="center",
            bbox=dict(boxstyle="round,pad=0.3", fc="#ECFDF5", ec="#10B981", lw=0.9))

plt.tight_layout()
plt.savefig(os.path.join(DIAG_DIR, "w4_large_latency_by_tx.png"), dpi=300)
plt.close(fig)

# Chart 4: Disk Storage Overhead (Data KB vs Index KB vs Unused KB across scales & plans)
fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(13.5, 5.2), dpi=300)
x_s = np.arange(len(SCALES)) * 1.15
w = 0.28

for idx, (plan, hatch, lbl_suffix) in enumerate([
    ("PA0", "", "PA0"),
    ("PA1", "//", "PA1"),
    ("PA2", "..", "PA2"),
]):
    data_mb = [st_sum[(st_sum["Scale"] == s) & (st_sum["Plan"] == plan)]["TotalDataKB"].iloc[0] / 1024.0 for s in SCALES]
    idx_mb = [st_sum[(st_sum["Scale"] == s) & (st_sum["Plan"] == plan)]["TotalIndexKB"].iloc[0] / 1024.0 for s in SCALES]
    pos = x_s + (idx - 1) * (w + 0.03)
    ax1.bar(pos, data_mb, w, color="#3B82F6", alpha=0.85 if idx == 0 else (0.75 if idx == 1 else 0.95),
            edgecolor="white", label="Data (Clustered/Table)" if idx == 0 else None)
    ax1.bar(pos, idx_mb, w, bottom=data_mb, color=COLOR_ACCENT if idx > 0 else "#94A3B8",
            edgecolor="white", hatch=hatch,
            label=("Index gốc (PA0)" if idx == 0 else ("Index bổ sung (PA1/PA2)" if idx == 1 else None)))
    for p, d, ix in zip(pos, data_mb, idx_mb):
        tot_mb = d + ix
        y_off = 0.22 if idx != 1 else 0.55
        ax1.text(p, tot_mb + y_off, f"{lbl_suffix}\n{tot_mb:.2f} MB", ha="center", va="bottom", fontsize=7.0, fontweight="bold", color="#1E293B")

ax1.set_xticks(x_s)
ax1.set_xticklabels(scale_xlabels, fontsize=9)
ax1.set_ylabel("Dung lượng sử dụng thực tế (MB)", fontsize=9.5)
ax1.set_ylim(0, max((st_sum["TotalDataKB"] + st_sum["TotalIndexKB"]) / 1024.0) * 1.32)
ax1.set_title("Dung lượng Data vs Index (PA0 → PA1 → PA2)", fontsize=11, fontweight="bold", pad=10, color="#0F172A")
ax1.grid(axis="y")
ax1.legend(frameon=True, fontsize=8.5, loc="upper left")

# Panel 2: Top 8 tables storage breakdown on LARGE PA2
top8 = df_st[(df_st["Scale"] == "LARGE") & (df_st["Plan"] == "PA2")].sort_values("ReservedKB", ascending=False).head(8).iloc[::-1]
y_pos = np.arange(len(top8))
ax2.barh(y_pos, top8["DataKB"], color="#3B82F6", label="Data KB", edgecolor="white")
ax2.barh(y_pos, top8["IndexKB"], left=top8["DataKB"], color=COLOR_ACCENT, label="Nonclustered Index KB", edgecolor="white")
ax2.barh(y_pos, top8["UnusedKB"], left=top8["DataKB"] + top8["IndexKB"], color="#CBD5E1", label="Unused KB", edgecolor="white")
for y, (_, r) in zip(y_pos, top8.iterrows()):
    ax2.text(r["ReservedKB"] + 30, y, f"{r['ReservedKB']:,} KB ({r['NonclusteredIndexCount']} NCI)", va="center", fontsize=7.8, color="#1E293B")

ax2.set_yticks(y_pos)
ax2.set_yticklabels(top8["TableName"], fontsize=8.5)
ax2.set_xlabel("Dung lượng cấp phát Reserved (KB)", fontsize=9.5)
ax2.set_xlim(0, top8["ReservedKB"].max() * 1.38)
ax2.set_title("Top 8 bảng chiếm dung lượng lớn nhất (LARGE – PA2)", fontsize=11, fontweight="bold", pad=10, color="#0F172A")
ax2.grid(axis="x")
ax2.legend(frameon=True, fontsize=8.2, loc="lower right")

fig.suptitle("FitLife Hub – Phân tích dung lượng lưu trữ (Disk Storage) & chi phí không gian của Index", fontsize=12.5, fontweight="bold", y=0.99, color="#0F172A")
plt.tight_layout(rect=[0, 0, 1, 0.94])
plt.savefig(os.path.join(DIAG_DIR, "w4_storage_overhead.png"), dpi=300)
plt.close(fig)

# Chart 5: Execution Plan Scan vs Seek shift + Extract Table (T08 vs T08b vs W_REFRESH) on LARGE
fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(13, 5.0), dpi=300)

pl_core_l = df_plan[(df_plan["Scale"] == "LARGE") & (df_plan["Transaction"].isin(CORE_TXS))]
plan_agg = pl_core_l.groupby("Plan", as_index=False).agg(
    Scans=("TotalScanOps", "sum"),
    Seeks=("TotalSeekOps", "sum"),
    Stmts=("PlanStatements", "sum"),
).set_index("Plan").loc[PLANS]

xp = np.arange(len(PLANS))
wp = 0.32
b_sc = ax1.bar(xp - wp / 2, plan_agg["Scans"], wp, label="Scan Operators (Table/Clustered Scan)", color=COLOR_PA0, edgecolor="white")
b_sk = ax1.bar(xp + wp / 2, plan_agg["Seeks"], wp, label="Seek Operators (Index/Clustered Seek)", color=COLOR_PA2, edgecolor="white")
for bar in b_sc:
    v = bar.get_height()
    ax1.text(bar.get_x() + bar.get_width() / 2, v + 8, f"{int(v)}", ha="center", va="bottom", fontsize=9, fontweight="bold", color="#991B1B")
for bar in b_sk:
    v = bar.get_height()
    ax1.text(bar.get_x() + bar.get_width() / 2, v + 8, f"{int(v)}", ha="center", va="bottom", fontsize=9, fontweight="bold", color="#065F46")

ax1.set_xticks(xp)
ax1.set_xticklabels(["PA0\n(Baseline)", "PA1\n(10 Index)", "PA2\n(Full 06_opt)"], fontsize=9.5)
ax1.set_ylabel("Tổng số toán tử vật lý (T01–T08)", fontsize=9.5)
ax1.set_ylim(0, max(plan_agg["Scans"].max(), plan_agg["Seeks"].max()) * 1.22)
ax1.set_title("Dịch chuyển toán tử Scan → Seek trong Execution Plan (LARGE)", fontsize=10.5, fontweight="bold", pad=10, color="#0F172A")
ax1.grid(axis="y")
ax1.legend(frameon=True, fontsize=8.5, loc="upper right")

# Panel 2: Revenue reporting trade-off on LARGE (T08 PA0 vs T08 PA1/PA2 vs T08b Extract vs W_REFRESH)
rev_labels = ["T08 (PA0)\nTrực tiếp gốc", "T08 (PA1/PA2)\nCó IX_DoanhThu", "T08b (PA2)\nTK_DOANH_THU_THANG", "W_REFRESH (PA2)\nLàm mới định kỳ"]
rev_reads = [
    agg[(agg["Scale"] == "LARGE") & (agg["Plan"] == "PA0") & (agg["Transaction"] == "T08")]["AvgLogicalReads"].iloc[0],
    agg[(agg["Scale"] == "LARGE") & (agg["Plan"] == "PA2") & (agg["Transaction"] == "T08")]["AvgLogicalReads"].iloc[0],
    agg[(agg["Scale"] == "LARGE") & (agg["Plan"] == "PA2") & (agg["Transaction"] == "T08b")]["AvgLogicalReads"].iloc[0],
    agg[(agg["Scale"] == "LARGE") & (agg["Plan"] == "PA2") & (agg["Transaction"] == "W_REFRESH")]["AvgLogicalReads"].iloc[0],
]
rev_ms = [
    agg[(agg["Scale"] == "LARGE") & (agg["Plan"] == "PA0") & (agg["Transaction"] == "T08")]["AvgWorkloadMs"].iloc[0],
    agg[(agg["Scale"] == "LARGE") & (agg["Plan"] == "PA2") & (agg["Transaction"] == "T08")]["AvgWorkloadMs"].iloc[0],
    agg[(agg["Scale"] == "LARGE") & (agg["Plan"] == "PA2") & (agg["Transaction"] == "T08b")]["AvgWorkloadMs"].iloc[0],
    agg[(agg["Scale"] == "LARGE") & (agg["Plan"] == "PA2") & (agg["Transaction"] == "W_REFRESH")]["AvgWorkloadMs"].iloc[0],
]
rev_colors = [COLOR_PA0, COLOR_PA1, COLOR_PA2, COLOR_ACCENT]
xr = np.arange(len(rev_labels))
bars_r = ax2.bar(xr, rev_reads, 0.52, color=rev_colors, edgecolor="white")
for bar, r_val, m_val in zip(bars_r, rev_reads, rev_ms):
    ax2.text(bar.get_x() + bar.get_width() / 2, r_val + 10, f"{r_val:.0f} reads\n({m_val:.1f} ms)", ha="center", va="bottom", fontsize=8.2, fontweight="bold", color="#1E293B")

ax2.set_xticks(xr)
ax2.set_xticklabels(rev_labels, fontsize=8.2)
ax2.set_ylabel("Logical Reads trung bình (trang 8KB)", fontsize=9.5)
ax2.set_ylim(0, max(rev_reads) * 1.28)
ax2.set_title("Đánh đổi Extract Table doanh thu trên tập LARGE (Step 5.6)", fontsize=10.5, fontweight="bold", pad=10, color="#0F172A")
ax2.grid(axis="y")

fig.suptitle("FitLife Hub – Phân tích Actual Execution Plan & Bảng tổng hợp doanh thu (LARGE)", fontsize=12.5, fontweight="bold", y=0.99, color="#0F172A")
plt.tight_layout(rect=[0, 0, 1, 0.94])
plt.savefig(os.path.join(DIAG_DIR, "w4_plan_scans_vs_seeks.png"), dpi=300)
plt.close(fig)

print("\nCharts saved successfully to docs/diagrams/w4_*.png")
