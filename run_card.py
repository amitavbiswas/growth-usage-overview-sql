"""Runs one dashboard card on the sample database, the way Metabase does.

Metabase fills {{name}} with the filter value and drops a [[ ... ]] part when its filter is empty.

    python run_card.py 01 --compare Week
    python run_card.py 05 --compare Day --date 2026-11-30
    python run_card.py 12
"""
import argparse
import re
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).parent
NOW_UTC = "2026-12-01 03:00:00"          # the sample ends on 30 Nov 2026, so the clock is fixed here


def find_mysql():
    default = Path(r"C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe")
    return shutil.which("mysql") or (str(default) if default.exists() else "mysql")


def fill(sql, **values):
    values = {key: value for key, value in values.items() if value}
    sql = "\n".join(line for line in sql.splitlines() if not line.lstrip().startswith("--"))

    def optional(match):
        names = re.findall(r"{{(\w+)}}", match[1])
        return match[1] if all(name in values for name in names) else ""
    sql = re.sub(r"\[\[(.*?)\]\]", optional, sql, flags=re.S)
    return re.sub(r"{{(\w+)}}", lambda match: "'" + values[match[1]].replace("'", "''") + "'", sql)


def run(card, compare="Week", date=None, plan=None, now=NOW_UTC, database="growth_usage_demo", extra=()):
    path = next((ROOT / "sql").glob(f"{card}-*.sql"))
    sql = fill(path.read_text(encoding="utf-8"), compare_by=compare, end_date=date, plan=plan)
    script = f"set time_zone = '+00:00'; set timestamp = unix_timestamp('{now}');\n{sql};"
    done = subprocess.run([find_mysql(), "-h", "127.0.0.1", "-u", "root", "--batch", "--default-character-set=utf8mb4", *extra, database],
                          input=script.encode(), capture_output=True)
    if done.returncode:
        raise RuntimeError(f"{path.name}: {done.stderr.decode()}")
    lines = [line.split("\t") for line in done.stdout.decode("utf-8").replace("\r", "").splitlines()]
    return [dict(zip(lines[0], (None if cell == "NULL" else cell for cell in line))) for line in lines[1:]]


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("card", help="card number, for example 01 or 11a")
    parser.add_argument("--compare", default="Week", choices=["Day", "Week", "Month"])
    parser.add_argument("--date")
    parser.add_argument("--plan", choices=["Paid", "Trial", "Free"])
    parser.add_argument("mysql", nargs=argparse.REMAINDER, help="extra mysql options, for example -p or --port=3307")
    given = parser.parse_args()
    rows = run(given.card, given.compare, given.date, given.plan, extra=given.mysql)
    for row in rows:
        print(" | ".join(f"{key}: {value}" for key, value in row.items()))
