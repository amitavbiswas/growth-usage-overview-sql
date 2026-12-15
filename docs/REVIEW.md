# Code review

The queries here are a reviewed version of the ones behind the dashboard. This page lists what the review found and what was changed.

## Changed in this version

| # | Cards | Found | Changed |
|---|---|---|---|
| 1 | 01, 05, 08, 10, 11a, 11b, 12, 13 | Every row in the session table counted as a visit, whatever its `source`. Rows written by a job would count as active shops | Only `source = 'live'` counts |
| 2 | 10 | The top of the percentage counted every shop that used a feature, the bottom only shops with a session. It could pass 100% | Both sides use the same active shops |
| 3 | 03, 04, 10 | Deleted entries were counted, but cards 06 and 07 left them out | Deleted entries are left out wherever the queries know the column |
| 4 | 04 | A shop that only used the newer due book was not counted as activated | Both due tables are checked |
| 5 | 02, 03 | A day with nothing to count returned no row, so the card looked broken | The card shows 0 |
| 6 | 11a, 11b, 12 | The month difference was written out 24 times in each query | It is worked out once, in `cohort_age` |
| 7 | 02, 03, 04, 06, 07, 10 | Two columns were built and never used | Removed |
| 8 | 10 | The total was read with four small subqueries. In a test with changed data, MySQL stopped with "returns more than 1 row" | The total is one row, joined once |

## Still open

| # | Cards | Point | Advice |
|---|---|---|---|
| 9 | 01 to 08, 10, 13 | The plan rule is repeated in every query | Keep it once as a Metabase snippet |
| 10 | All with a plan filter | The filter uses today's plan for past dates | Keep a history of plan changes |
| 11 | 06, 07 | The limit of 1,000,000 is fixed. A real sale above it is lost | Show how many entries were left out |
| 12 | 11a, 11b, 12 | The first month comes from sessions, not from registration. Shops older than the session table look new | Compare the cohort size with registrations |
| 13 | All | `interval 6 hour` is correct only when the server clock is UTC and saved times are local | Check both before use |

## Speed

The session cards need to find live rows by date, and all sessions of one shop. These two indexes cover both:

```sql
create index sessions_by_date on app_sessions (source, started_at, shop_id);
create index sessions_by_shop on app_sessions (shop_id, started_at);
```

The cohort cards read all sessions up to the report date to find each shop's first month. On a large table, keep the first session date in a small table and refresh it once a day.

## A check worth keeping

Look at active shops by hour. People open an app through the day. If almost all activity sits in one hour, a job is writing the rows. The second check is the share of rows per source:

```sql
select
    date(app_sessions.started_at) as activity_date,
    app_sessions.source,
    count(distinct app_sessions.shop_id) as shops
from app_sessions
where app_sessions.started_at >= curdate() - interval 14 day
group by date(app_sessions.started_at), app_sessions.source
order by activity_date, app_sessions.source;
```
