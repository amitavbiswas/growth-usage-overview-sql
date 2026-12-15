"""Draws the dashboard from the sample data, one HTML page per tab.

    python docs/render_dashboard.py        (writes docs/build/day.html, week.html and month.html)
"""
import sys
from html import escape
from pathlib import Path

ROOT = Path(__file__).parent.parent
sys.path.insert(0, str(ROOT))
from run_card import run                 # noqa: E402

BLUE, ORANGE, VIOLET, GREEN, GREY = "#257de0", "#f47230", "#6a4ce2", "#008a17", "#8a8a8a"
STYLE = """
*{box-sizing:border-box;margin:0}body{font:15px/1.45 'Segoe UI',system-ui,sans-serif;color:#191919;background:#f9f9f9;padding:32px;width:1400px}
h1{font-size:27px}h2{font-size:19px;margin:30px 0 12px}.note{color:#666;margin-top:4px}
.grid{display:grid;gap:14px}.card{background:#fff;border:1px solid #e7e7e7;border-radius:8px;padding:18px 20px}
.card h3{font-size:15px;font-weight:600}.card p{color:#666;font-size:13px}.big{font-size:40px;font-weight:600;margin:8px 0 2px}
.up{color:#006c10}.down{color:#b3282a}table{border-collapse:collapse;width:100%;font-variant-numeric:tabular-nums}
td,th{padding:7px 8px;text-align:right;font-weight:400;border-bottom:1px solid #efefef}th{color:#666;font-size:13px}td:first-child,th:first-child{text-align:left}
.key{display:inline-flex;align-items:center;gap:6px;margin-right:16px;color:#666;font-size:13px}.key i{width:14px;height:3px;display:inline-block}
.heat td{border:2px solid #fff;text-align:center}.heat td:first-child,.heat td:nth-child(2){text-align:left}svg text{font:12px 'Segoe UI',sans-serif;fill:#666}
"""


def number(value):
    return None if value is None else float(value)


def key(items):
    return "".join(f'<span class="key"><i style="background:{color}"></i>{name}</span>' for name, color in items)


def lines(labels, series, width, height, from_zero=False):
    values = [value for _, _, points in series for value in points if value is not None]
    low, high = (0 if from_zero else min(values)), max(values)
    step = next(size for size in (1, 2, 5, 10, 20, 25, 50, 100, 200, 500, 1000) if (high - low) / size <= 5)
    low, high = low // step * step, -(-high // step) * step
    if low == high:
        high += step
    left, right, top, bottom = 44, 24, 12, 30
    x = lambda i: left + (width - left - right) * i / max(1, len(labels) - 1)
    y = lambda v: top + (height - top - bottom) * (1 - (v - low) / (high - low))
    out, tick = [f'<svg width="{width}" height="{height}" viewBox="0 0 {width} {height}">'], low
    while tick <= high:
        out.append(f'<line x1="{left}" x2="{width - right}" y1="{y(tick):.1f}" y2="{y(tick):.1f}" stroke="#e7e7e7"/><text x="{left - 8}" y="{y(tick) + 4:.1f}" text-anchor="end">{tick:g}</text>')
        tick += step
    every = -(-len(labels) // 8)
    for i, label in enumerate(labels):
        if i % every == 0:
            out.append(f'<text x="{x(i):.1f}" y="{height - 8}" text-anchor="middle">{label}</text>')
    for color, dash, points in series:
        path, pen = "", "M"
        for i, value in enumerate(points):
            if value is None:
                pen = "M"
            else:
                path += f"{pen}{x(i):.1f} {y(value):.1f}"
                pen = "L"
        out.append(f'<path d="{path}" fill="none" stroke="{color}" stroke-width="2" stroke-linejoin="round" {"stroke-dasharray=\'5 5\'" if dash else ""}/>')
    return "".join(out) + "</svg>"


def tile(title, card, column, compare, suffix=""):
    rows = run(card, compare)
    now = number(rows[-1][column]) if rows else None
    before = number(rows[0][column]) if len(rows) > 1 else None
    if now is None:
        return f'<div class="card"><h3>{title}</h3><div class="big">No new shops</div></div>'
    change = ""
    if before:
        gap = now - before if suffix else 100 * (now / before - 1)
        unit = " points" if suffix else "%"
        change = f'<span class="{"up" if gap >= 0 else "down"}">{"▲" if gap >= 0 else "▼"} {abs(gap):.1f}{unit}</span> '
    before_text = "no value before" if before is None else f"before: {before:,.0f}{suffix}"
    return f'<div class="card"><h3>{title}</h3><div class="big">{now:,.0f}{suffix}</div><p>{change}{before_text}</p></div>'


def heat(card, title):
    out = f'<div class="card" style="margin-top:14px"><h3>{title}</h3><table class="heat"><tr><th>First month</th><th style="text-align:left">Shops</th>' + "".join(f'<th style="text-align:center">{n}</th>' for n in range(12)) + "</tr>"
    for row in run(card):
        out += f'<tr><td>{row["cohort_month"]}</td><td>{row["shops"]}</td>'
        for n in range(12):
            value = number(row[f"month_{n}"])
            if value is None:
                out += "<td></td>"
            else:
                share = value / 100 * 0.6
                red, green, blue = (round(255 + (base - 255) * share) for base in (37, 125, 224))
                out += f'<td style="background:rgb({red},{green},{blue})">{value:.0f}%</td>'
        out += "</tr>"
    return out + "</table></div>"


def page(compare, words):
    points = run("05", compare)
    labels = [row["point"] if compare == "Day" else row["point"][5:] for row in points]
    body = '<div class="grid" style="grid-template-columns:repeat(4,1fr)">' + tile("Active shops", "01", "active_shops", compare) + tile("New registrations", "02", "new_registrations", compare) \
        + tile("Transactions recorded", "03", "transactions_recorded", compare) + tile("Registration to activation", "04", "activation_rate_pct", compare, "%") + "</div>"
    body += '<div class="grid" style="grid-template-columns:860px 1fr;margin-top:14px"><div class="card"><h3>Active shops, this period and the one before</h3>' + key([("This period", BLUE), ("Previous period (dashed)", GREY)]) \
        + lines(labels, [(GREY, True, [number(row["previous_period"]) for row in points]), (BLUE, False, [number(row["this_period"]) for row in points])], 815, 290) + "</div>"
    colors = {"Sales": BLUE, "Expense": ORANGE, "Due": VIOLET}
    body += '<div class="card"><h3>Sales, expense and due share</h3>' + key(colors.items())
    for row in run("06", compare):
        whole = sum(number(row[name.lower()]) for name in colors)
        body += f'<p style="margin-top:14px">{row["period"]}</p><div style="display:flex;gap:2px;height:22px">' + "".join(f'<div style="width:{100 * number(row[name.lower()]) / whole:.2f}%;background:{color}"></div>' for name, color in colors.items()) + "</div>"
    body += '<table style="margin-top:16px"><tr><th>Type</th><th>Share</th><th>Change, points</th><th>Before</th></tr>'
    for row in run("07", compare):
        body += f'<tr><td>{row["category"]}</td><td>{row["share_pct"]}%</td><td>{number(row["change_points"]):+.1f}</td><td>{row["previous_share_pct"]}%</td></tr>'
    body += "</table></div></div><h2>Stickiness and feature use</h2>"
    body += '<div class="grid" style="grid-template-columns:360px 560px 1fr"><div class="card"><h3>How often shops come back</h3><table style="margin-top:8px">' + "".join(f'<tr><td>{row["metric"]}</td><td>{row["value"]}</td></tr>' for row in run("08")) + "</table></div>"
    points = run("13")
    body += '<div class="card"><h3>Shops active in the last 30, 7 and 1 days</h3>' + key([("30 days", BLUE), ("7 days", GREEN), ("1 day", ORANGE)]) \
        + lines([row["activity_date"][5:] for row in points], [(color, False, [number(row[column]) for row in points]) for color, column in ((BLUE, "active_30_days"), (GREEN, "active_7_days"), (ORANGE, "active_1_day"))], 515, 230, True) + "</div>"
    body += '<div class="card"><h3>Feature adoption, % of active shops</h3><div style="margin-top:8px">'
    for row in run("10", compare):
        body += f'<div style="display:flex;justify-content:space-between;font-size:13px;margin-top:7px"><span>{escape(row["feature"])}</span><span>{row["used_by_pct"]}%</span></div><div style="height:7px;border-radius:0 4px 4px 0;width:{row["used_by_pct"] or 0}%;background:{BLUE}"></div>'
    body += "</div></div></div><h2>Monthly retention: shops grouped by their first month, % active in each month after</h2>"
    body += heat("11a", "All shops") + heat("12", "Paid shops") + heat("11b", "Unpaid shops")
    return f'<!doctype html><meta charset="utf-8"><title>{compare}</title><style>{STYLE}</style><h1>Growth and Usage Overview</h1><p class="note">{words}. <b>Sample data: every number here is invented.</b></p><div style="height:18px"></div>{body}'


if __name__ == "__main__":
    target = Path(__file__).parent / "build"
    target.mkdir(exist_ok=True)
    for compare, words in (("Day", "Yesterday and the day before"), ("Week", "Last 7 days and the 7 days before"), ("Month", "Last 30 days and the 30 days before")):
        (target / f"{compare.lower()}.html").write_text(page(compare, words), encoding="utf-8")
        print(compare, "done")
