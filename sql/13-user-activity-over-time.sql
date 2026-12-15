-- 13 User Activity Over Time
-- filters: end_date = last day included (empty = yesterday, Dhaka time), plan = Paid / Trial / Free
-- active shop = a shop with at least one live app session on that day (rows written by jobs are left out)
-- like Google Analytics: shops active in the last 1, 7 and 30 days, for each of the last 30 days
with settings (report_end) as (
    -- report_end is the day after the last day included
    select date(coalesce([[{{end_date}} + interval 1 day,]] date(now() + interval 6 hour)))
),
active_days (shop_id, activity_date) as (
    select distinct app_sessions.shop_id, date(app_sessions.started_at)
    from app_sessions
    join settings
      on app_sessions.started_at >= settings.report_end - interval 59 day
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
shop_days (shop_id, activity_date, next_activity_date) as (
    select
        active_days.shop_id,
        active_days.activity_date,
        lead(active_days.activity_date) over (partition by active_days.shop_id order by active_days.activity_date)
    from active_days
),
window_changes (change_date, change_1_day, change_7_days, change_30_days) as (
    -- each active day counts a shop for the next 1, 7 or 30 days, or until its next active day takes over,
    -- so a shop is never counted twice and a running total gives the distinct active shops per day
    select shop_days.activity_date, 1, 1, 1 from shop_days
    union all
    select shop_days.activity_date + interval 1 day, -1, 0, 0 from shop_days
    union all
    select least(shop_days.activity_date + interval 7 day, coalesce(shop_days.next_activity_date, '9999-12-31')), 0, -1, 0 from shop_days
    union all
    select least(shop_days.activity_date + interval 30 day, coalesce(shop_days.next_activity_date, '9999-12-31')), 0, 0, -1 from shop_days
),
daily_changes (change_date, change_1_day, change_7_days, change_30_days) as (
    select window_changes.change_date, sum(window_changes.change_1_day), sum(window_changes.change_7_days), sum(window_changes.change_30_days)
    from window_changes
    group by window_changes.change_date
),
running_totals (activity_date, active_30_days, active_7_days, active_1_day) as (
    select
        daily_changes.change_date,
        sum(daily_changes.change_30_days) over (order by daily_changes.change_date),
        sum(daily_changes.change_7_days) over (order by daily_changes.change_date),
        sum(daily_changes.change_1_day) over (order by daily_changes.change_date)
    from daily_changes
),
activity_report (activity_date, active_30_days, active_7_days, active_1_day) as (
    select
        running_totals.activity_date,
        running_totals.active_30_days,
        running_totals.active_7_days,
        running_totals.active_1_day
    from running_totals
    join settings
    where running_totals.activity_date >= settings.report_end - interval 30 day
      and running_totals.activity_date < settings.report_end
)
select * from activity_report order by activity_date
