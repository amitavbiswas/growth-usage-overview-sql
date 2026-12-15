-- 04 Registration to Activation
-- filters: compare_by = Day / Week / Month, end_date = last day included (empty = yesterday, Dhaka time), plan = Paid / Trial / Free
-- activated = a new shop that made a sale, due, expense or purchase entry in the same period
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
new_shops (shop_id, period_start, period_end) as (
    select
        shops.id,
        if(shops.created_at >= bounds.this_start, date(bounds.this_start), date(bounds.prev_start)),
        if(shops.created_at >= bounds.this_start, bounds.this_end, bounds.prev_end)
    from shops
    join bounds
      on shops.created_at >= bounds.prev_start
     and shops.created_at < bounds.this_end
    where (shops.created_at < bounds.prev_end or shops.created_at >= bounds.this_start)
    [[and shops.id in (
        select subscriptions.shop_id
        from subscriptions
        where case {{plan}}
            when 'Paid' then subscriptions.package in ('STANDARD', 'ADVANCED')
            when 'Trial' then subscriptions.package = 'FREE' and subscriptions.end_date >= date(now() + interval 6 hour)
            else subscriptions.package = 'FREE' and (subscriptions.end_date < date(now() + interval 6 hour) or subscriptions.end_date is null)
        end
    )]]
),
activated_shops (shop_id, period_start, is_activated) as (
    select
        new_shops.shop_id,
        new_shops.period_start,
        exists (select 1 from orders where orders.shop_id = new_shops.shop_id and orders.deleted_at is null and orders.created_at < new_shops.period_end)
        or exists (select 1 from dues where dues.shop_id = new_shops.shop_id and dues.deleted_at is null and dues.created_at < new_shops.period_end)
        or exists (select 1 from due_entries where due_entries.shop_id = new_shops.shop_id and due_entries.deleted_at is null and due_entries.created_at < new_shops.period_end)
        or exists (select 1 from expenses where expenses.shop_id = new_shops.shop_id and expenses.deleted_at is null and expenses.created_at < new_shops.period_end)
        or exists (select 1 from purchases where purchases.shop_id = new_shops.shop_id and purchases.created_at < new_shops.period_end)
    from new_shops
),
activation_report (period_start, registrations, activated, activation_rate_pct) as (
    select
        activated_shops.period_start,
        count(*),
        sum(activated_shops.is_activated),
        round(100 * avg(activated_shops.is_activated), 1)
    from activated_shops
    group by activated_shops.period_start
)
select * from activation_report order by period_start
