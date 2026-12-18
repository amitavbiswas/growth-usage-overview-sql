<!-- house-style -->
<div align="center">

<a href="https://amitavbiswas.github.io/work/growth-usage-overview.html"><img src="screenshots/sample-week.png" alt="Week view, drawn from the sample data in this repository" width="100%"></a>

# Growth and Usage Overview (SQL)

<p><b>Thirteen MySQL queries behind a growth and usage dashboard: active shops, activation, feature use and 12-month retention.</b></p>

<p><img src="https://img.shields.io/badge/MySQL-8-ffb547?style=flat-square&labelColor=070b1a&logo=mysql&logoColor=white" alt="MySQL 8">
<img src="https://img.shields.io/badge/BI-Metabase-ffb547?style=flat-square&labelColor=070b1a&logo=metabase&logoColor=white" alt="BI Metabase">
<img src="https://img.shields.io/badge/Python-tests-ffb547?style=flat-square&labelColor=070b1a&logo=python&logoColor=white" alt="Python tests">
<img src="https://img.shields.io/badge/Data-sample%20only-ffb547?style=flat-square&labelColor=070b1a" alt="Data sample only"></p>

<p><a href="https://amitavbiswas.github.io/work/growth-usage-overview.html">Case study</a> &nbsp;·&nbsp; <a href="#what-each-card-answers">What each card answers</a> &nbsp;·&nbsp; <a href="#run-it-yourself">Run it yourself</a> &nbsp;·&nbsp; <a href="#tests">Tests</a></p>

</div>

---

| At a glance | |
|---|---|
| **Queries** | 13, one per dashboard card |
| **Filters** | one date, one plan |
| **Compare by** | day, week or month |
| **Data** | made up, with tests |

Built by **Amitav Biswas**, Senior Data & BI Analyst, for a digital product company in Bangladesh.

*Drawn from the sample data in this repository. Every number in the pictures is invented.*

## The problem

Small shops use the app to record sales, dues, expenses and purchases. Each team had its own question about them, and no shared page to answer it.

- Are more shops using the app than last week, or only more shops signing up?
- Do new shops record anything, or do they register and leave?
- Which features do shops really use?
- How many shops are still here after one month, three months and a year?
- Do paying shops stay longer than free ones?

## What each card answers

| Card | Question | How it is measured |
|---|---|---|
| [01 Active shops](sql/01-active-shops.sql) | How many shops used the app? | Distinct shops with a live app session in the period |
| [02 New registrations](sql/02-new-registrations.sql) | How many shops joined? | Shops created in the period |
| [03 Transactions recorded](sql/03-transactions-recorded.sql) | How much work is done in the app? | Sales recorded, without deleted ones |
| [04 Registration to activation](sql/04-registration-to-activation.sql) | Do new shops start working? | New shops that recorded a sale, due, expense or purchase in the same period ÷ new shops |
| [05 Daily active shops](sql/05-daily-active-shops-this-vs-previous-period.sql) | Which day or hour changed? | By hour in the day view, by day in the other two, with the previous period on the same axis |
| [06](sql/06-sales-expense-due-share.sql) and [07 Sales, expense and due share](sql/07-sales-expense-due-share-change.sql) | What kind of money do shops record? | Share of the total amount, and the change in points |
| [08 Daily, weekly, monthly active](sql/08-daily-weekly-monthly-active.sql) | How often do shops come back? | Daily ÷ weekly, daily ÷ monthly and weekly ÷ monthly |
| [10 Feature adoption](sql/10-feature-adoption.sql) | Which features are used? | Active shops that used the feature ÷ all active shops |
| [11a All](sql/11a-all-shops-retention-cohort.sql), [11b unpaid](sql/11b-unpaid-shops-retention-cohort.sql) and [12 paid shops retention](sql/12-paid-shops-retention-cohort.sql) | How many shops stay? | Shops grouped by first month, % active in each later month |
| [13 Activity over time](sql/13-user-activity-over-time.sql) | Is the active base growing? | Shops active in the last 1, 7 and 30 days, for each of 30 days |

There is no card 09. The design had install data, which the database does not hold, so card 04 took its place.

## How it works

```mermaid
flowchart LR
    F[Filters<br/>date, plan, compare] --> S[settings<br/>report end, period length]
    S --> B[bounds<br/>this period, previous period]
    A[App sessions<br/>live rows only] --> U[Active shops<br/>cards 01, 05, 08, 13]
    R[Shops] --> G[Growth<br/>cards 02, 04]
    E[Sales, dues, expenses,<br/>purchases, products, contacts] --> M[Use and money<br/>cards 03, 06, 07, 10]
    A --> C[Retention<br/>cards 11a, 11b, 12]
    B --> U & G & M
    S --> C
    U & G & M & C --> D[One dashboard<br/>day, week and month tabs]
```

Every query starts with the same two steps, so all cards always talk about the same dates.

### 1. A fair comparison

`bounds` builds two periods of equal length. If the chosen date is today, both periods stop at the same time of day. At 3 pm, today is compared with yesterday until 3 pm, not with the whole of yesterday.

### 2. Only real activity counts as active

A session table can hold rows written by a job, for example a history import. Those rows are not people. Every usage card keeps `source = 'live'` only. The sample data has such rows on purpose, and the tests fail if a card counts them.

### 3. Twelve months of retention in one number per shop

A plain retention query joins sessions to itself once per month. Here each shop gets one whole number, and each bit is one month.

```sql
bit_or(1 << months_before_the_last_month)     -- write: this shop was active in that month
active_periods >> (months_since - 3) & 1      -- read: was it active 3 months after it started?
```

The session table is read once for the first month and once for the bits, whatever the number of columns.

### 4. Active in the last 30 days, for every day, without counting a shop twice

Counting distinct shops for 30 different 30-day windows is heavy. Card 13 uses a running total instead. Each active day adds the shop for the next 1, 7 or 30 days. If the shop comes back earlier, the next visit takes over. So the running total is the distinct count.

### 5. Money without double counting

- A due created by an unpaid sale is already inside sales, so only dues written by hand count as due.
- Single entries above 1,000,000 are left out as typing mistakes.
- Deleted entries are left out.

## Who uses it, and for what

| Team | Question it can settle | What to do next |
|---|---|---|
| Management | Did growth come from new shops or from old shops using more? | Put effort into the side that is falling |
| Product | Is a feature used by few active shops? | Fix it, explain it or stop building on it |
| Marketing | Did a campaign bring shops that record something? | Judge a campaign by activation, not by sign-ups |
| Customer success | Which month loses the most shops? | Call shops before that month, not after |
| Sales | Do paying shops stay longer? | Show the difference when a shop decides on a plan |

### Reading it in two minutes

1. **Top row.** Look at active shops and activation together. More sign-ups with less activation means the wrong shops are joining, or the first steps are hard.
2. **Daily chart.** Find the day that moved. A quiet Friday is normal, a quiet Monday is not.
3. **Stickiness.** A higher daily ÷ monthly means shops open the app on more days of the month.
4. **Retention.** Read down a column. If month 1 gets better for newer rows, a change in the product is working.
5. **Small numbers.** With fewer than about 30 new shops, a percentage jumps by itself. Read the count first.

## What it gives the company

- One definition of "active", used by every card.
- The same page for day, week and month, so a one-day drop is not mistaken for a trend.
- A check on growth: sign-ups, first use and staying are seen side by side.

The effect on sales or retention has not been measured, so no result is claimed here.

## Run it yourself

You need MySQL 8 and Python 3.12 or newer. No extra Python package is needed.

```
mysql -u root < sample/sample_data.sql
python run_card.py 01 --compare Week
python run_card.py 05 --compare Day
python run_card.py 12
python tests/test_cards.py
```

`run_card.py` fills the filters the way Metabase does: `{{name}}` gets the value, and a `[[ ... ]]` part is dropped when its filter is empty. If your MySQL user `root` has a password, set it in the `MYSQL_PWD` environment variable first. The runner and the tests both use it.

### Use it in Metabase

1. Make one SQL question per file in `sql/`.
2. Set `compare_by` and `plan` as text variables and `end_date` as a date variable. Give `compare_by` the default `Week`.
3. Make a dashboard with three tabs, and connect `compare_by` to Day, Week and Month.
4. Change the table names, the plan names and `interval 6 hour` (Dhaka time) to match your database.

## Tests

**13 cards, 54 filter combinations, 32,979 values compared. All match**, on MySQL 8.0.44. I also removed the main rules from the SQL on purpose, in 21 separate tries. The test caught all 21.

The test works out each card again in plain Python from the same rows, and compares it with the SQL. It covers day, week and month, all three plans, an earlier date, and a report opened in the middle of the day.

The sample data has traps: rows written by a job at midnight, sessions without a shop, deleted sales, typing mistakes and dues that are already counted as sales.

## Limits

- **The plan filter knows only today's plan.** A shop that paid last month and stopped is shown under its plan of today.
- **The last month is not finished.** The last filled cell of each retention row keeps growing until the month ends.
- **A session that passes midnight** counts on the day it started.
- **Registration and activation are small numbers** in the day view. Use week or month for decisions.

More in the [code review](docs/REVIEW.md).

## Files

| Path | What it is |
|---|---|
| [`sql/`](sql) | The 13 queries |
| [`docs/REVIEW.md`](docs/REVIEW.md) | Code review: what was found and what changed |
| [`sample/`](sample) | Sample data and the script that makes it |
| [`run_card.py`](run_card.py) | Runs one card outside Metabase |
| [`tests/test_cards.py`](tests/test_cards.py) | Checks every card against Python |
| [`docs/render_dashboard.py`](docs/render_dashboard.py) | Draws the dashboard pictures |

<details>
<summary>Day and month views, sample data</summary>

![Day view, sample data](screenshots/sample-day.png)
![Month view, sample data](screenshots/sample-month.png)

</details>

## Note on data

Table and plan names are generalised. This repository holds no production data and no production screenshots.

---

<div align="center">

<b>Amitav Biswas</b> · Senior Data &amp; BI Analyst · Dhaka, Bangladesh

<a href="https://amitavbiswas.github.io">Portfolio</a> &nbsp;·&nbsp; <a href="https://amitavbiswas.github.io/work/growth-usage-overview.html">Case study</a> &nbsp;·&nbsp; <a href="https://www.linkedin.com/in/amitavbiswas/">LinkedIn</a> &nbsp;·&nbsp; <a href="https://github.com/amitavbiswas">More projects</a>

</div>
