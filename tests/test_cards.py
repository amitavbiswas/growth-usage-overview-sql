"""Works out every card again in plain Python and compares it with the SQL result.

    python sample/generate_sample.py
    mysql -u root < sample/sample_data.sql
    python tests/test_cards.py
"""
import sys
from collections import defaultdict
from datetime import datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).parent.parent
sys.path[:0] = [str(ROOT), str(ROOT / "sample")]
from generate_sample import build                 # noqa: E402
from run_card import run                           # noqa: E402

DATA = {}
for table, rows in build().items():
    columns = {"shops": "id created_at deleted_at", "subscriptions": "id shop_id package end_date",
               "subscription_items": "id shop_id amount", "app_sessions": "id shop_id source started_at last_activity_at",
               "orders": "id shop_id total created_at deleted_at", "dues": "id shop_id amount created_at deleted_at",
               "due_entries": "id shop_id amount order_id purchase_id created_at deleted_at",
               "expenses": "id shop_id amount created_at deleted_at"}.get(table, "id shop_id created_at").split()
    DATA[table] = [dict(zip(columns, row)) for row in rows]
LIVE = [row for row in DATA["app_sessions"] if row["source"] == "live" and row["shop_id"]]
PAYING = {row["shop_id"] for row in DATA["subscription_items"] if row["amount"] > 0}
DAY = timedelta(days=1)
checks = 0


def same(card, name, sql_value, python_value, tolerance=0.051):
    global checks
    checks += 1
    if sql_value is None or python_value is None:
        good = sql_value is None and python_value is None
    else:
        good = abs(float(sql_value) - float(python_value)) <= tolerance
    assert good, f"{card} {name}: SQL {sql_value}, Python {python_value}"


def plan_shops(plan, today):
    if not plan:
        return None
    found = set()
    for row in DATA["subscriptions"]:
        paid = row["package"] != "FREE"
        trial = not paid and row["end_date"] is not None and row["end_date"] >= today
        if plan == ("Paid" if paid else "Trial" if trial else "Free"):
            found.add(row["shop_id"])
    return found


def month_number(moment):
    return moment.year * 12 + moment.month


def check(compare, date, plan, now_utc):
    local = datetime.fromisoformat(now_utc) + timedelta(hours=6)
    today = datetime(local.year, local.month, local.day)
    end = datetime.fromisoformat(date) + DAY if date else today
    length = {"Day": 1, "Week": 7, "Month": 30}[compare]
    stop = min(end, local)
    this = (end - length * DAY, stop)
    before = (end - 2 * length * DAY, stop - length * DAY)
    chosen = plan_shops(plan, today)
    allowed = lambda shop: chosen is None or shop in chosen
    inside = lambda moment, span: span[0] <= moment < span[1]
    go = lambda card: run(card, compare, date, plan, now=now_utc)
    active = [{s["shop_id"] for s in LIVE if inside(s["started_at"], span) and allowed(s["shop_id"])} for span in (before, this)]

    rows = {row["period_start"][:10]: int(row["active_shops"]) for row in go("01")}
    for span, shops in zip((before, this), active):
        same("01", compare, rows.get(str(span[0].date()), 0), len(shops))
    for card, table, column in (("02", "shops", "new_registrations"), ("03", "orders", "transactions_recorded")):
        rows = go(card)
        assert len(rows) == 2
        for row, span in zip(rows, (before, this)):
            same(card, compare, row[column], sum(
                inside(item["created_at"], span) and allowed(item.get("shop_id", item["id"]))
                and (table == "shops" or not item["deleted_at"]) for item in DATA[table]))

    rows = {row["period_start"][:10]: row for row in go("04")}
    for span in (before, this):
        new = [shop["id"] for shop in DATA["shops"] if inside(shop["created_at"], span) and allowed(shop["id"])]
        done = {item["shop_id"] for table in ("orders", "dues", "due_entries", "expenses", "purchases") for item in DATA[table]
                if item["created_at"] < span[1] and not item.get("deleted_at")}
        row = rows.get(str(span[0].date()))
        assert bool(row) == bool(new)
        if new:
            same("04", "registrations", row["registrations"], len(new))
            same("04", "rate", row["activation_rate_pct"], 100 * len(done & set(new)) / len(new))

    points = defaultdict(lambda: [set(), set()])
    for session in LIVE:
        for side, span in enumerate((this, before)):
            if inside(session["started_at"], span) and allowed(session["shop_id"]):
                start = session["started_at"]
                midnight = datetime(start.year, start.month, start.day)
                if compare == "Day":
                    for hour in range(24):
                        if start < midnight + timedelta(hours=hour + 1) and session["last_activity_at"] >= midnight + timedelta(hours=hour):
                            points[f"{hour:02d}:00"][side].add(session["shop_id"])
                else:
                    points[str((midnight + side * length * DAY).date())][side].add(session["shop_id"])
    rows = go("05")
    assert {row["point"] for row in rows} == set(points)
    for row in rows:
        for side, column in enumerate(("this_period", "previous_period")):
            same("05", row["point"], row[column], len(points[row["point"]][side]) or None)

    money = {}
    for label, span in (("This period", this), ("Previous period", before)):
        good = lambda item, value: inside(item["created_at"], span) and allowed(item["shop_id"]) and not item["deleted_at"] and value <= 1000000
        money[label] = dict(
            sales=sum(item["total"] for item in DATA["orders"] if good(item, item["total"])),
            expense=sum(item["amount"] for item in DATA["expenses"] if good(item, item["amount"])),
            due=sum(item["amount"] for item in DATA["due_entries"] if good(item, item["amount"]) and item["amount"] > 0
                    and item["order_id"] is None and item["purchase_id"] is None))
    for row in go("06"):
        for column in ("sales", "expense", "due"):
            same("06", column, row[column], money[row["period"]][column], 0.51)
    for row in go("07"):
        key = row["category"].lower()
        share = [100 * money[label][key] / sum(money[label].values()) if sum(money[label].values()) else None for label in ("This period", "Previous period")]
        same("07", key, row["share_pct"], share[0])
        same("07", key, row["previous_share_pct"], share[1])
        if None not in share:
            same("07", key, row["change_points"], share[0] - share[1])

    by_day = defaultdict(set)
    for session in LIVE:
        if session["started_at"] < end and allowed(session["shop_id"]):
            by_day[datetime(*session["started_at"].timetuple()[:3])].add(session["shop_id"])
    last = lambda until, count: set().union(*(by_day.get(until - n * DAY, set()) for n in range(1, count + 1)))
    week = [len(by_day[end - n * DAY]) for n in range(1, 8) if by_day.get(end - n * DAY)]
    daily, weekly, monthly = sum(week) / len(week), len(last(end, 7)), len(last(end, 30))
    for row, value in zip(go("08"), (round(daily), weekly, monthly, 100 * daily / weekly, 100 * daily / monthly, 100 * weekly / monthly)):
        same("08", row["metric"], row["value"].replace(",", "").rstrip("%"), value, 0.6 if row["metric"].startswith("Daily active") else 0.06)

    features = {"Sales entry": ["orders"], "Due book (Baki Khata)": ["dues", "due_entries"], "Expense entry": ["expenses"],
                "Purchase entry": ["purchases"], "Product & stock list": ["products"], "Contacts (customer, supplier, staff)": ["customers", "suppliers"]}
    for row in go("10"):
        for shops, span, column in zip(active, (before, this), ("previous_pct", "used_by_pct")):
            users = {item["shop_id"] for table in features[row["feature"]] for item in DATA[table] if inside(item["created_at"], span) and not item.get("deleted_at")}
            same("10", row["feature"], row[column], 100 * len(users & shops) / len(shops) if shops else None)
            assert row[column] is None or float(row[column]) <= 100

    for row in go("13"):
        until = datetime.fromisoformat(row["activity_date"]) + DAY
        for column, count in (("active_1_day", 1), ("active_7_days", 7), ("active_30_days", 30)):
            same("13", f"{row['activity_date']} {column}", row[column], len(last(until, count)))

    months = defaultdict(set)
    for session in LIVE:
        if session["started_at"] < end:
            months[session["shop_id"]].add(month_number(session["started_at"]))
    final = month_number(end - DAY)
    for card, keep in (("11a", lambda shop: True), ("11b", lambda shop: shop not in PAYING), ("12", lambda shop: shop in PAYING)):
        groups = defaultdict(list)
        for shop, seen in months.items():
            if keep(shop) and min(seen) >= final - 11:
                groups[min(seen)].append(seen)
        rows = go(card)
        assert len(rows) == len(groups)
        for row in rows:
            first = month_number(datetime.fromisoformat(row["cohort_start"]))
            same(card, "shops", row["shops"], len(groups[first]))
            for n in range(12):
                expected = 100 * sum(first + n in seen for seen in groups[first]) / len(groups[first]) if first + n <= final else None
                same(card, f"{row['cohort_month']} month {n}", row[f"month_{n}"], expected)


if __name__ == "__main__":
    runs = 0
    for now in ("2026-12-01 03:00:00", "2026-11-30 09:30:00"):       # the next morning, and the middle of the last day
        for compare in ("Day", "Week", "Month"):
            for date in (None, "2026-11-30", "2026-08-15"):
                for plan in (None, "Paid", "Trial", "Free"):
                    if plan and date == "2026-08-15":
                        continue                                      # the plan filter knows only today's plan
                    check(compare, date, plan, now)
                    runs += 1
    print(f"all good: 13 cards, {runs} filter combinations, {checks:,} values compared")
