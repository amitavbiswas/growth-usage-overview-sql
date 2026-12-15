-- 01 Active Shops
-- filters: compare_by = Day / Week / Month, end_date = last day included (empty = yesterday, Dhaka time), plan = Paid / Trial / Free
-- active shop = a shop with at least one live app session on that day (rows written by jobs are left out)
with settings (report_end, period_days) as (
    -- report_end is the day after the last day included
    select
        date(coalesce([[{{end_date}} + interval 1 day,]] date(now() + interval 6 hour))),
        case {{compare_by}} when 'Day' then 1 when 'Month' then 30 else 7 end
),
bounds (this_start, this_end, prev_start, prev_end, report_end, period_days) as (
    -- when the end date is today, both periods stop at the same time of day so they stay comparable
    select
        settings.report_end - interval settings.period_days day,
        least(timestamp(settings.report_end), now() + interval 6 hour),
        settings.report_end - interval (2 * settings.period_days) day,
        least(timestamp(settings.report_end), now() + interval 6 hour) - interval settings.period_days day,
        settings.report_end,
        settings.period_days
    from settings
),
shop_sessions (shop_id, period, session_date, started_at, last_seen_at) as (
    -- one row per app session, marked with the period it belongs to
    select
        app_sessions.shop_id,
        if(app_sessions.started_at >= bounds.this_start, 'this', 'previous'),
        date(app_sessions.started_at),
        app_sessions.started_at,
        app_sessions.last_activity_at
    from app_sessions
    join bounds
      on app_sessions.started_at >= bounds.prev_start
     and app_sessions.started_at < bounds.report_end
    where app_sessions.shop_id <> 0
      and app_sessions.source = 'live'
      and app_sessions.started_at < if(app_sessions.started_at >= bounds.this_start, bounds.this_end, bounds.prev_end)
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
active_report (period_start, active_shops) as (
    select
        if(shop_sessions.period = 'this', bounds.this_start, bounds.prev_start),
        count(distinct shop_sessions.shop_id)
    from shop_sessions
    join bounds
    group by 1
)
select * from active_report order by period_start
