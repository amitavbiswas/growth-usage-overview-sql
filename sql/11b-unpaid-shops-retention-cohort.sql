-- 11b Unpaid Shops Monthly Retention Cohort
-- filter: end_date = last day included (empty = yesterday, Dhaka time)
-- active shop = a shop with at least one live app session in that month (rows written by jobs are left out)
-- unpaid = the shop has never paid for a plan
-- each row = shops whose first live session is in that month; month 0 = 100%; column N = % of them active again N months later
-- the last month is usually not finished, so the last filled cell of every row is still growing
with settings (report_end, last_month_start) as (
    -- report_end is the day after the last day included; last_month_start is the first day of that last month
    select
        date(coalesce([[{{end_date}} + interval 1 day,]] date(now() + interval 6 hour))),
        date(date_format(coalesce([[{{end_date}},]] date(now() + interval 6 hour) - interval 1 day), '%Y-%m-01'))
),
shop_first_month (shop_id, first_month_start) as (
    -- the month of each shop's first live session; only shops that started in the last 12 months
    select
        app_sessions.shop_id,
        date(date_format(min(app_sessions.started_at), '%Y-%m-01'))
    from app_sessions
    join settings
      on app_sessions.started_at < settings.report_end
    where app_sessions.shop_id <> 0
      and app_sessions.source = 'live'
      and app_sessions.shop_id not in (
          select subscription_items.shop_id
          from subscription_items
          where subscription_items.amount > 0
            and subscription_items.shop_id is not null
      )
    group by app_sessions.shop_id, settings.last_month_start
    having min(app_sessions.started_at) >= settings.last_month_start - interval 11 month
),
shop_periods (shop_id, active_periods) as (
    -- one whole number per shop; bit k is on when the shop was active k months before the last month
    select
        app_sessions.shop_id,
        bit_or(1 << period_diff(date_format(settings.last_month_start, '%Y%m'), date_format(app_sessions.started_at, '%Y%m')))
    from app_sessions
    join settings
      on app_sessions.started_at >= settings.last_month_start - interval 11 month
     and app_sessions.started_at < settings.report_end
    where app_sessions.shop_id <> 0
      and app_sessions.source = 'live'
    group by app_sessions.shop_id
),
cohort_age (shop_id, first_month_start, months_since) as (
    -- how many months passed between the shop's first month and the last month
    select
        shop_first_month.shop_id,
        shop_first_month.first_month_start,
        period_diff(date_format(settings.last_month_start, '%Y%m'), date_format(shop_first_month.first_month_start, '%Y%m'))
    from shop_first_month
    join settings
),
cohort_report (cohort_start, cohort_month, shops, month_0, month_1, month_2, month_3, month_4, month_5, month_6, month_7, month_8, month_9, month_10, month_11) as (
    -- read one bit per month; a cell shows only when that later month is inside the report
    select
        cohort_age.first_month_start,
        date_format(cohort_age.first_month_start, '%b %Y'),
        count(*),
        if(cohort_age.months_since >= 0, round(100 * sum(shop_periods.active_periods >> (cohort_age.months_since - 0) & 1) / count(*), 1), null),
        if(cohort_age.months_since >= 1, round(100 * sum(shop_periods.active_periods >> (cohort_age.months_since - 1) & 1) / count(*), 1), null),
        if(cohort_age.months_since >= 2, round(100 * sum(shop_periods.active_periods >> (cohort_age.months_since - 2) & 1) / count(*), 1), null),
        if(cohort_age.months_since >= 3, round(100 * sum(shop_periods.active_periods >> (cohort_age.months_since - 3) & 1) / count(*), 1), null),
        if(cohort_age.months_since >= 4, round(100 * sum(shop_periods.active_periods >> (cohort_age.months_since - 4) & 1) / count(*), 1), null),
        if(cohort_age.months_since >= 5, round(100 * sum(shop_periods.active_periods >> (cohort_age.months_since - 5) & 1) / count(*), 1), null),
        if(cohort_age.months_since >= 6, round(100 * sum(shop_periods.active_periods >> (cohort_age.months_since - 6) & 1) / count(*), 1), null),
        if(cohort_age.months_since >= 7, round(100 * sum(shop_periods.active_periods >> (cohort_age.months_since - 7) & 1) / count(*), 1), null),
        if(cohort_age.months_since >= 8, round(100 * sum(shop_periods.active_periods >> (cohort_age.months_since - 8) & 1) / count(*), 1), null),
        if(cohort_age.months_since >= 9, round(100 * sum(shop_periods.active_periods >> (cohort_age.months_since - 9) & 1) / count(*), 1), null),
        if(cohort_age.months_since >= 10, round(100 * sum(shop_periods.active_periods >> (cohort_age.months_since - 10) & 1) / count(*), 1), null),
        if(cohort_age.months_since >= 11, round(100 * sum(shop_periods.active_periods >> (cohort_age.months_since - 11) & 1) / count(*), 1), null)
    from cohort_age
    join shop_periods
      on shop_periods.shop_id = cohort_age.shop_id
    group by cohort_age.first_month_start, cohort_age.months_since
)
select * from cohort_report order by cohort_start
