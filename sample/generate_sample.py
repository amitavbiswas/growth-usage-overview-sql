"""Makes the sample data. Every shop, sale and session here is invented.

Run:  python sample/generate_sample.py      (writes sample/sample_data.sql)

Traps are planted on purpose, so a query that forgets a rule gives a wrong number:
  - session rows written by a job at midnight (source = 'backfill')
  - sessions with shop_id 0
  - deleted sales, dues and expenses
  - typing mistakes above 1,000,000
  - dues created by an unpaid sale (they are already counted as sales)
"""
import random
from datetime import datetime, timedelta, date
from pathlib import Path

LAST_DAY = date(2026, 11, 30)
FIRST_DAY = date(2025, 12, 1)
TABLES = {
    "shops": "id int primary key, created_at datetime, deleted_at datetime",
    "subscriptions": "id int primary key, shop_id int, package varchar(20), end_date datetime",
    "subscription_items": "id int primary key, shop_id int, amount decimal(12,2)",
    "app_sessions": "id int primary key, shop_id int, source varchar(20), started_at datetime, last_activity_at datetime, key (source, started_at, shop_id), key (shop_id, started_at)",
    "orders": "id int primary key, shop_id int, total decimal(14,2), created_at datetime, deleted_at datetime, key (created_at), key (shop_id, created_at)",
    "dues": "id int primary key, shop_id int, amount decimal(14,2), created_at datetime, deleted_at datetime, key (created_at), key (shop_id, created_at)",
    "due_entries": "id int primary key, shop_id int, amount decimal(14,2), order_id int, purchase_id int, created_at datetime, deleted_at datetime, key (created_at), key (shop_id, created_at)",
    "expenses": "id int primary key, shop_id int, amount decimal(14,2), created_at datetime, deleted_at datetime, key (created_at), key (shop_id, created_at)",
    "purchases": "id int primary key, shop_id int, created_at datetime, key (created_at), key (shop_id, created_at)",
    "products": "id int primary key, shop_id int, created_at datetime, key (created_at)",
    "customers": "id int primary key, shop_id int, created_at datetime, key (created_at)",
    "suppliers": "id int primary key, shop_id int, created_at datetime, key (created_at)",
}


def build(seed=11):
    rnd = random.Random(seed)
    data = {name: [] for name in TABLES}

    def add(table, *values):
        data[table].append((len(data[table]) + 1, *values))

    days = (LAST_DAY - FIRST_DAY).days + 1
    for shop_id in range(1, 701):
        opened = FIRST_DAY + timedelta(days=int(days * rnd.random() ** 0.8))
        created = datetime.combine(opened, datetime.min.time()) + timedelta(minutes=rnd.randint(480, 1200))
        data["shops"].append((shop_id, created, None))
        paid = rnd.random() < 0.28
        if paid:
            add("subscriptions", shop_id, rnd.choice(["STANDARD", "ADVANCED"]), created + timedelta(days=365))
            add("subscription_items", shop_id, rnd.choice([1200, 2500]))
        else:
            add("subscriptions", shop_id, "FREE", created + timedelta(days=14) if rnd.random() < 0.9 else None)
            if rnd.random() < 0.3:
                add("subscription_items", shop_id, 0)
        stay = 0.955 if paid else 0.80                      # chance to stay active from month to month
        rate = rnd.uniform(0.25, 0.75) if paid else rnd.uniform(0.06, 0.4)
        taste = {name: rnd.random() < chance for name, chance in
                 dict(orders=.85, due=.6, expenses=.4, purchases=.35, products=.5, customers=.45, suppliers=.2).items()}
        month = None
        for offset in range((LAST_DAY - opened).days + 1):
            day = opened + timedelta(days=offset)
            if month != (day.year, day.month):
                if month and rnd.random() > stay:
                    if rnd.random() < 0.75:
                        break                               # the shop left
                month = (day.year, day.month)
            weekend = 0.6 if day.weekday() == 4 else 1.0    # Friday is quiet
            if offset and rnd.random() > rate * weekend:
                continue
            midnight = datetime.combine(day, datetime.min.time())
            start = created if offset == 0 else midnight + timedelta(minutes=min(1439, max(0, int(rnd.gauss(900, 230)))))
            for _ in range(rnd.choice([1, 1, 1, 2])):
                add("app_sessions", shop_id, "live", start, start + timedelta(minutes=rnd.randint(1, 170)))
                start = min(start + timedelta(minutes=rnd.randint(5, 240)), midnight + timedelta(minutes=1439))
            at = start
            gone = lambda: at + timedelta(minutes=3) if rnd.random() < 0.06 else None
            if taste["orders"] and rnd.random() < 0.75:
                for _ in range(rnd.randint(1, 4)):
                    total = 9999999 if rnd.random() < 0.002 else round(rnd.lognormvariate(7.2, 0.8), 2)
                    add("orders", shop_id, total, at, gone())
                    if rnd.random() < 0.15:
                        add("due_entries", shop_id, round(total * 0.4, 2), len(data["orders"]), None, at, None)
            if taste["due"] and rnd.random() < 0.35:
                add("due_entries", shop_id, round(rnd.lognormvariate(6.8, 0.7), 2) * rnd.choice([1, 1, 1, -1]), None, None, at, gone())
                if rnd.random() < 0.3:
                    add("dues", shop_id, round(rnd.lognormvariate(6.5, 0.7), 2), at, gone())
            if taste["expenses"] and rnd.random() < 0.3:
                add("expenses", shop_id, round(rnd.lognormvariate(6.2, 0.7), 2), at, gone())
            for table in ("purchases", "products", "customers", "suppliers"):
                if taste[table] and rnd.random() < 0.15:
                    add(table, shop_id, at)
    for offset in range(days):                              # trap: rows written by a job, not by people
        midnight = datetime.combine(FIRST_DAY + timedelta(days=offset), datetime.min.time())
        for shop_id in rnd.sample(range(1, 901), 12):
            start = midnight + timedelta(seconds=rnd.randint(0, 18))
            add("app_sessions", shop_id, "backfill", start, start + timedelta(minutes=rnd.randint(2, 28)))
        if offset % 5 == 0:                                 # trap: no shop behind the session
            add("app_sessions", 0, "live", midnight + timedelta(hours=11), midnight + timedelta(hours=12))
    return data


def to_sql(data, database="growth_usage_demo"):
    def show(value):
        if value is None:
            return "null"
        return str(value) if isinstance(value, (int, float)) else f"'{value}'"
    out = ["-- Invented sample data. Made by sample/generate_sample.py",
           f"drop database if exists {database};", f"create database {database};", f"use {database};"]
    for table, columns in TABLES.items():
        out.append(f"create table {table} ({columns});")
        rows = data[table]
        for start in range(0, len(rows), 1000):
            out.append(f"insert into {table} values\n" + ",\n".join(
                "(" + ",".join(map(show, row)) + ")" for row in rows[start:start + 1000]) + ";")
    return "\n".join(out) + "\n"


if __name__ == "__main__":
    data = build()
    target = Path(__file__).with_name("sample_data.sql")
    target.write_text(to_sql(data), encoding="utf-8", newline="\n")
    print({name: len(rows) for name, rows in data.items()}, f"{target.stat().st_size / 1e6:.1f} MB")
