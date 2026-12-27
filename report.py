"""Reads the mart.rpt_* views and writes the Excel MIS report, README charts and dashboard."""
import json
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import pandas as pd
import psycopg

OUT = Path(__file__).parent / "output"
INK, GREY, BLUE, PINK = "#06222e", "#8fa3ab", "#2f7f9f", "#e0156a"


def read(cur, relation, order_by):
    cur.execute(f"SELECT * FROM {relation} ORDER BY {order_by}")
    df = pd.DataFrame(cur.fetchall(), columns=[c.name for c in cur.description])
    # PostgreSQL numerics arrive as Decimal, which Excel and matplotlib do not accept
    for col in df.columns[df.dtypes == object]:
        try:
            df[col] = pd.to_numeric(df[col])
        except (ValueError, TypeError):
            pass
    return df


def check(monthly, state, dash):
    """Every report table must add up to the same totals."""
    delivered, late = monthly.delivered_orders.sum(), monthly.late_orders.sum()
    assert delivered == state.delivered_orders.sum() == dash.delivered.sum()
    assert late == state.late_orders.sum() == dash.late.sum()
    assert monthly.orders.sum() == dash.orders.sum()
    assert monthly.late_seller.sum() == dash.late_seller.sum()
    # The dashboard rounds sales to whole BRL per row, so allow half a real per row
    assert abs(monthly.sales_value.sum() - dash.sales.sum()) <= len(dash) / 2


def write_excel(monthly, state, delay, sellers, dq):
    with pd.ExcelWriter(OUT / "delivery_sla_mis_report.xlsx", engine="xlsxwriter") as xl:
        wb = xl.book
        title = wb.add_format({"bold": True, "font_size": 16, "font_color": INK})
        head = wb.add_format({"bold": True, "font_color": "white", "bg_color": INK,
                              "text_wrap": True, "valign": "top"})
        note = wb.add_format({"italic": True, "font_color": "#555555"})
        fmt = {k: wb.add_format({"num_format": v}) for k, v in
               {"int": "#,##0", "pct": "0.0%", "dec": "0.00", "month": "mmm yyyy"}.items()}

        summary = wb.add_worksheet("Summary")

        def sheet(name, df):
            df.to_excel(xl, sheet_name=name, index=False, startrow=1, header=False)
            ws = xl.sheets[name]
            for i, col in enumerate(df.columns):
                ws.write(0, i, col.replace("_", " ").capitalize(), head)
                kind = ("month" if col == "month_start"
                        else "pct" if any(k in col for k in ("rate", "share", "growth"))
                        else "dec" if col.startswith("avg")
                        else "int" if pd.api.types.is_numeric_dtype(df[col]) else None)
                width = 14 if kind else min(60, max(14, df[col].astype(str).str.len().max() + 2))
                ws.set_column(i, i, width, fmt.get(kind))
            ws.freeze_panes(1, 1)
            ws.autofilter(0, 0, len(df), len(df.columns) - 1)
            return ws

        m_ws = sheet("Monthly", monthly)
        sheet("States", state)
        sheet("Review by delay", delay.drop(columns="sort_key"))
        sheet("Sellers", sellers.head(100))
        sheet("Data quality", dq.assign(failed_share=dq.failed_rows / dq.tested_rows))

        # Summary formulas point at the Monthly sheet, so the totals can be traced
        last = len(monthly) + 1
        col = {c: chr(65 + i) for i, c in enumerate(monthly.columns)}
        rng = lambda c: f"Monthly!{col[c]}2:{col[c]}{last}"
        t = monthly.sum(numeric_only=True)
        summary.set_column(0, 0, 44)
        summary.set_column(1, 1, 16)
        summary.write("A1", "Delivery SLA report, Jan 2017 to Aug 2018", title)
        rows = [
            ("Orders placed", f"=SUM({rng('orders')})", "int", t.orders),
            ("Sales value (BRL, excluding freight)", f"=SUM({rng('sales_value')})", "int", t.sales_value),
            ("Delivered orders", f"=SUM({rng('delivered_orders')})", "int", t.delivered_orders),
            ("Late orders", f"=SUM({rng('late_orders')})", "int", t.late_orders),
            ("Late rate", "=B6/B5", "pct", t.late_orders / t.delivered_orders),
            ("Late orders delayed in transit", f"=SUM({rng('late_transit')})/B6", "pct", t.late_transit / t.late_orders),
            ("Late orders from late seller handover", f"=SUM({rng('late_seller')})/B6", "pct", t.late_seller / t.late_orders),
        ]
        for r, (label, formula, kind, value) in enumerate(rows, start=3):
            summary.write(r - 1, 0, label)
            summary.write_formula(r - 1, 1, formula, fmt[kind], value)
        summary.write("A10", "Late = delivered after the promised date (calendar days). Source: public Olist dataset.", note)

        chart = wb.add_chart({"type": "column"})
        chart.add_series({"name": "Late rate", "fill": {"color": PINK}, "gap": 40,
                          "categories": f"=Monthly!$A$2:$A${last}",
                          "values": f"=Monthly!${col['late_rate']}$2:${col['late_rate']}${last}"})
        chart.set_title({"name": "Late deliveries, % of delivered orders"})
        chart.set_legend({"none": True})
        chart.set_x_axis({"num_format": "mmm yy"})
        chart.set_y_axis({"num_format": "0%", "major_gridlines": {"visible": True, "line": {"color": "#dddddd"}}})
        chart.set_size({"width": 860, "height": 340})
        summary.insert_chart("A12", chart)


def style(ax, title):
    ax.set_title(title, loc="left", fontsize=13, fontweight="bold", color=INK, pad=14)
    ax.spines[["top", "right", "left"]].set_visible(False)
    ax.tick_params(length=0, colors="#444444")


def write_charts(monthly, state, delay):
    save = lambda name: (plt.tight_layout(), plt.savefig(OUT / "images" / name, dpi=130), plt.close())

    _, ax = plt.subplots(figsize=(9, 4))
    peak = monthly.late_rate > 0.10
    pct = monthly.late_rate * 100
    ax.bar(range(len(monthly)), pct, width=0.72, color=[PINK if p else GREY for p in peak])
    for i in monthly.index[peak]:
        ax.text(i, pct[i] + 0.4, f"{pct[i]:.1f}%", ha="center", fontsize=9, color=INK)
    ax.set_xticks(range(0, len(monthly), 2), [f"{d:%b %y}" for d in monthly.month_start[::2]])
    ax.set_yticks(range(0, 21, 5), [f"{v}%" for v in range(0, 21, 5)])
    style(ax, "Three months hold almost half of all late orders")
    ax.set_xlabel("Purchase month (bars: late orders as % of delivered orders)", color="#444444")
    save("monthly_late_rate.png")

    _, ax = plt.subplots(figsize=(9, 3.2))
    ax.barh(delay.delay_bucket[::-1], delay.avg_review[::-1], height=0.62,
            color=[PINK, PINK, PINK, GREY])
    for i, v in enumerate(delay.avg_review[::-1]):
        ax.text(v + 0.05, i, f"{v:.2f}", va="center", fontsize=10, color=INK)
    ax.set_xlim(0, 5)
    ax.set_xlabel("Average review score (1 to 5)", color="#444444")
    style(ax, "Reviews collapse once an order is 4 or more days late")
    save("review_by_delay.png")

    top = state.head(8)[::-1]
    _, ax = plt.subplots(figsize=(9, 4.4))
    y = range(len(top))
    ax.barh([i + 0.2 for i in y], top.share_of_late * 100, height=0.36, color=PINK, label="Share of late orders")
    ax.barh([i - 0.2 for i in y], top.share_of_orders * 100, height=0.36, color=GREY, label="Share of delivered orders")
    for i, (a, b) in enumerate(zip(top.share_of_late, top.share_of_orders)):
        ax.text(a * 100 + 0.5, i + 0.2, f"{a:.0%}", va="center", fontsize=9, color=INK)
        ax.text(b * 100 + 0.5, i - 0.2, f"{b:.0%}", va="center", fontsize=9, color=INK)
    ax.set_yticks(list(y), top.customer_state)
    ax.xaxis.set_major_formatter(lambda v, _: f"{v:.0f}%")
    ax.legend(frameon=False, loc="lower right")
    style(ax, "Rio de Janeiro (RJ): 13% of orders, 23% of late orders")
    save("state_share.png")


def write_dashboard(dash):
    template = (Path(__file__).parent / "dashboard_template.html").read_text(encoding="utf-8")
    data = json.dumps(dash.to_dict("split", index=False)["data"], separators=(",", ":"))
    (OUT / "dashboard.html").write_text(template.replace("/*ROWS*/[]", data), encoding="utf-8")


def main():
    (OUT / "images").mkdir(parents=True, exist_ok=True)
    with psycopg.connect() as conn, conn.cursor() as cur:
        monthly = read(cur, "mart.rpt_monthly", "month_start")
        state = read(cur, "mart.rpt_state", "late_orders DESC")
        delay = read(cur, "mart.rpt_review_by_delay", "sort_key")
        sellers = read(cur, "mart.rpt_seller_late", "seller_rank")
        dash = read(cur, "mart.rpt_dashboard", "month, state")
        dq = read(cur, "mart.dq_results", "check_no")
    check(monthly, state, dash)
    write_excel(monthly, state, delay, sellers, dq)
    write_charts(monthly, state, delay)
    write_dashboard(dash)
    print(f"{monthly.late_orders.sum():,} late of {monthly.delivered_orders.sum():,} delivered; totals reconcile. Files in {OUT}")


if __name__ == "__main__":
    main()
