-- 05 Daily Active Shops This vs Previous Period
-- filters: compare_by = Day / Week / Month, end_date = last day included (empty = yesterday, Dhaka time), plan = Paid / Trial / Free
-- active shop = a shop with at least one live app session on that day (rows written by jobs are left out)
-- Day compare: shops with the app open in each hour (first open to last seen); Week / Month: shops per day, previous period shifted onto this period's dates
with recursive hours (hour_number) as (
    select 0
    union all
    select hours.hour_number + 1 from hours where hours.hour_number < 23
),
settings (report_end, period_days) as (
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
chart_points (point, period, shop_id) as (
    select lpad(hours.hour_number, 2, '0'), shop_sessions.period, shop_sessions.shop_id
    from shop_sessions
    join bounds
    join hours
      on shop_sessions.started_at < timestamp(shop_sessions.session_date) + interval (hours.hour_number + 1) hour
     and shop_sessions.last_seen_at >= timestamp(shop_sessions.session_date) + interval hours.hour_number hour
    where bounds.period_days = 1
    union all
    select
        date_format(shop_sessions.session_date + interval if(shop_sessions.period = 'previous', bounds.period_days, 0) day, '%Y-%m-%d'),
        shop_sessions.period,
        shop_sessions.shop_id
    from shop_sessions
    join bounds
    where bounds.period_days > 1
),
chart_report (point, this_period, previous_period) as (
    select
        if(length(chart_points.point) = 2, concat(chart_points.point, ':00'), chart_points.point),
        nullif(count(distinct if(chart_points.period = 'this', chart_points.shop_id, null)), 0),
        nullif(count(distinct if(chart_points.period = 'previous', chart_points.shop_id, null)), 0)
    from chart_points
    group by chart_points.point
)
select * from chart_report order by point
