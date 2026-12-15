-- 08 Daily Weekly Monthly Active
-- filters: end_date = last day included (empty = yesterday, Dhaka time), plan = Paid / Trial / Free
-- active shop = a shop with at least one live app session on that day (rows written by jobs are left out)
with settings (report_end) as (
    -- report_end is the day after the last day included
    select date(coalesce([[{{end_date}} + interval 1 day,]] date(now() + interval 6 hour)))
),
active_days (shop_id, activity_date) as (
    select distinct app_sessions.shop_id, date(app_sessions.started_at)
    from app_sessions
    join settings
      on app_sessions.started_at >= settings.report_end - interval 30 day
     and app_sessions.started_at < settings.report_end
    where app_sessions.shop_id <> 0
      and app_sessions.source = 'live'
      [[and app_sessions.shop_id in (
          select subscriptions.shop_id
          from subscriptions
          where case {{plan}}
              when 'Paid' then subscriptions.package in ('STANDARD', 'ADVANCED')
              when 'Trial' then subscriptions.package = 'FREE' and subscriptions.end_date >= date(now() + interval 6 hour)
              else subscriptions.package = 'FREE' and (subscriptions.end_date < date(now() + interval 6 hour) or subscriptions.end_date is null)
          end
      )]]
),
daily_counts (activity_date, active_shops) as (
    select active_days.activity_date, count(*)
    from active_days
    join settings
    where active_days.activity_date >= settings.report_end - interval 7 day
    group by active_days.activity_date
),
active_counts (daily_active, weekly_active, monthly_active) as (
    select
        (select avg(daily_counts.active_shops) from daily_counts),
        (select count(distinct active_days.shop_id) from active_days join settings where active_days.activity_date >= settings.report_end - interval 7 day),
        (select count(distinct active_days.shop_id) from active_days)
),
stickiness_report (sort_order, metric, value) as (
    select 1, 'Daily active (avg of last 7 days)', format(active_counts.daily_active, 0) from active_counts
    union all select 2, 'Weekly active (last 7 days)', format(active_counts.weekly_active, 0) from active_counts
    union all select 3, 'Monthly active (last 30 days)', format(active_counts.monthly_active, 0) from active_counts
    union all select 4, 'Daily ÷ Weekly', concat(round(100 * active_counts.daily_active / active_counts.weekly_active, 1), '%') from active_counts
    union all select 5, 'Daily ÷ Monthly', concat(round(100 * active_counts.daily_active / active_counts.monthly_active, 1), '%') from active_counts
    union all select 6, 'Weekly ÷ Monthly', concat(round(100 * active_counts.weekly_active / active_counts.monthly_active, 1), '%') from active_counts
)
select stickiness_report.metric, stickiness_report.value from stickiness_report order by stickiness_report.sort_order
