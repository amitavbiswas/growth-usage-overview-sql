-- 02 New Registrations
-- filters: compare_by = Day / Week / Month, end_date = last day included (empty = yesterday, Dhaka time), plan = Paid / Trial / Free
with settings (report_end, period_days) as (
    -- report_end is the day after the last day included
    select
        date(coalesce([[{{end_date}} + interval 1 day,]] date(now() + interval 6 hour))),
        case {{compare_by}} when 'Day' then 1 when 'Month' then 30 else 7 end
),
bounds (this_start, this_end, prev_start, prev_end, period_days) as (
    -- when the end date is today, both periods stop at the same time of day so they stay comparable
    select
        timestamp(settings.report_end) - interval settings.period_days day,
        least(timestamp(settings.report_end), now() + interval 6 hour),
        timestamp(settings.report_end) - interval (2 * settings.period_days) day,
        least(timestamp(settings.report_end), now() + interval 6 hour) - interval settings.period_days day,
        settings.period_days
    from settings
),
periods (period_start, period_from, period_to) as (
    -- both periods always exist, so a day with nothing shows 0 and not an empty card
    select date(bounds.this_start), bounds.this_start, bounds.this_end from bounds
    union all
    select date(bounds.prev_start), bounds.prev_start, bounds.prev_end from bounds
),
registration_report (period_start, new_registrations) as (
    -- every shop created in the period
    select
        periods.period_start,
        count(shops.id)
    from periods
    left join shops
      on shops.created_at >= periods.period_from
     and shops.created_at < periods.period_to
     [[and shops.id in (
         select subscriptions.shop_id
         from subscriptions
         where case {{plan}}
             when 'Paid' then subscriptions.package in ('STANDARD', 'ADVANCED')
             when 'Trial' then subscriptions.package = 'FREE' and subscriptions.end_date >= date(now() + interval 6 hour)
             else subscriptions.package = 'FREE' and (subscriptions.end_date < date(now() + interval 6 hour) or subscriptions.end_date is null)
         end
     )]]
    group by periods.period_start
)
select * from registration_report order by period_start
