-- 10 Feature Adoption
-- filters: compare_by = Day / Week / Month, end_date = last day included (empty = yesterday, Dhaka time), plan = Paid / Trial / Free
-- % of active shops in the period that used each feature
-- both sides use the same live active shops, so a percentage can never pass 100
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
feature_shops (feature, period, shop_id) as (
    select 'Sales entry', if(orders.created_at >= bounds.this_start, 'this', 'previous'), orders.shop_id from orders
    join bounds
      on orders.created_at >= bounds.prev_start
     and orders.created_at < bounds.this_end
    where (orders.created_at < bounds.prev_end or orders.created_at >= bounds.this_start)
      and orders.deleted_at is null
    union
    select 'Due book (Baki Khata)', if(dues.created_at >= bounds.this_start, 'this', 'previous'), dues.shop_id from dues
    join bounds
      on dues.created_at >= bounds.prev_start
     and dues.created_at < bounds.this_end
    where (dues.created_at < bounds.prev_end or dues.created_at >= bounds.this_start)
      and dues.deleted_at is null
    union
    select 'Due book (Baki Khata)', if(due_entries.created_at >= bounds.this_start, 'this', 'previous'), due_entries.shop_id from due_entries
    join bounds
      on due_entries.created_at >= bounds.prev_start
     and due_entries.created_at < bounds.this_end
    where (due_entries.created_at < bounds.prev_end or due_entries.created_at >= bounds.this_start)
      and due_entries.deleted_at is null
    union
    select 'Expense entry', if(expenses.created_at >= bounds.this_start, 'this', 'previous'), expenses.shop_id from expenses
    join bounds
      on expenses.created_at >= bounds.prev_start
     and expenses.created_at < bounds.this_end
    where (expenses.created_at < bounds.prev_end or expenses.created_at >= bounds.this_start)
      and expenses.deleted_at is null
    union
    select 'Purchase entry', if(purchases.created_at >= bounds.this_start, 'this', 'previous'), purchases.shop_id from purchases
    join bounds
      on purchases.created_at >= bounds.prev_start
     and purchases.created_at < bounds.this_end
    where (purchases.created_at < bounds.prev_end or purchases.created_at >= bounds.this_start)
    union
    select 'Product & stock list', if(products.created_at >= bounds.this_start, 'this', 'previous'), products.shop_id from products
    join bounds
      on products.created_at >= bounds.prev_start
     and products.created_at < bounds.this_end
    where (products.created_at < bounds.prev_end or products.created_at >= bounds.this_start)
    union
    select 'Contacts (customer, supplier, staff)', if(customers.created_at >= bounds.this_start, 'this', 'previous'), customers.shop_id from customers
    join bounds
      on customers.created_at >= bounds.prev_start
     and customers.created_at < bounds.this_end
    where (customers.created_at < bounds.prev_end or customers.created_at >= bounds.this_start)
    union
    select 'Contacts (customer, supplier, staff)', if(suppliers.created_at >= bounds.this_start, 'this', 'previous'), suppliers.shop_id from suppliers
    join bounds
      on suppliers.created_at >= bounds.prev_start
     and suppliers.created_at < bounds.this_end
    where (suppliers.created_at < bounds.prev_end or suppliers.created_at >= bounds.this_start)
),
active_shops (period, shop_id) as (
    -- shops with a live app session in the period
    select distinct
        if(app_sessions.started_at >= bounds.this_start, 'this', 'previous'),
        app_sessions.shop_id
    from app_sessions
    join bounds
      on app_sessions.started_at >= bounds.prev_start
     and app_sessions.started_at < bounds.this_end
    where app_sessions.shop_id <> 0
      and app_sessions.source = 'live'
      and (app_sessions.started_at < bounds.prev_end or app_sessions.started_at >= bounds.this_start)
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
active_totals (this_active, previous_active) as (
    -- the bottom of the percentage, always exactly one row
    select
        sum(active_shops.period = 'this'),
        sum(active_shops.period = 'previous')
    from active_shops
),
feature_usage (feature, this_shops, previous_shops) as (
    -- the top of the percentage: active shops that used the feature in the same period
    select
        feature_shops.feature,
        count(distinct if(feature_shops.period = 'this', feature_shops.shop_id, null)),
        count(distinct if(feature_shops.period = 'previous', feature_shops.shop_id, null))
    from feature_shops
    join active_shops
      on active_shops.period = feature_shops.period
     and active_shops.shop_id = feature_shops.shop_id
    group by feature_shops.feature
),
adoption_report (feature, used_by_pct, change_points, previous_pct, shops) as (
    select
        feature_usage.feature,
        round(100 * feature_usage.this_shops / active_totals.this_active, 1),
        round(100 * feature_usage.this_shops / active_totals.this_active - 100 * feature_usage.previous_shops / active_totals.previous_active, 1),
        round(100 * feature_usage.previous_shops / active_totals.previous_active, 1),
        feature_usage.this_shops
    from feature_usage
    join active_totals
)
select * from adoption_report order by used_by_pct desc
