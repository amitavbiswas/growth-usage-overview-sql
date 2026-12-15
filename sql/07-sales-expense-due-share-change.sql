-- 07 Sales Expense Due Share Change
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
amounts (period, category, amount) as (
    -- single entries above 10 lakh are left out as test or typo entries
    select if(orders.created_at >= bounds.this_start, 'This period', 'Previous period'), 'sales', orders.total
    from orders
    join bounds
      on orders.created_at >= bounds.prev_start
     and orders.created_at < bounds.this_end
    where (orders.created_at < bounds.prev_end or orders.created_at >= bounds.this_start)
      and orders.deleted_at is null
      and orders.total <= 1000000
      [[and orders.shop_id in (
          select subscriptions.shop_id
          from subscriptions
          where case {{plan}}
              when 'Paid' then subscriptions.package in ('STANDARD', 'ADVANCED')
              when 'Trial' then subscriptions.package = 'FREE' and subscriptions.end_date >= date(now() + interval 6 hour)
              else subscriptions.package = 'FREE' and (subscriptions.end_date < date(now() + interval 6 hour) or subscriptions.end_date is null)
          end
      )]]
    union all
    select if(expenses.created_at >= bounds.this_start, 'This period', 'Previous period'), 'expense', expenses.amount
    from expenses
    join bounds
      on expenses.created_at >= bounds.prev_start
     and expenses.created_at < bounds.this_end
    where (expenses.created_at < bounds.prev_end or expenses.created_at >= bounds.this_start)
      and expenses.deleted_at is null
      and expenses.amount <= 1000000
      [[and expenses.shop_id in (
          select subscriptions.shop_id
          from subscriptions
          where case {{plan}}
              when 'Paid' then subscriptions.package in ('STANDARD', 'ADVANCED')
              when 'Trial' then subscriptions.package = 'FREE' and subscriptions.end_date >= date(now() + interval 6 hour)
              else subscriptions.package = 'FREE' and (subscriptions.end_date < date(now() + interval 6 hour) or subscriptions.end_date is null)
          end
      )]]
    union all
    -- due given by hand only: due rows created from an unpaid sale or purchase are already counted as sales
    select if(due_entries.created_at >= bounds.this_start, 'This period', 'Previous period'), 'due', due_entries.amount
    from due_entries
    join bounds
      on due_entries.created_at >= bounds.prev_start
     and due_entries.created_at < bounds.this_end
    where (due_entries.created_at < bounds.prev_end or due_entries.created_at >= bounds.this_start)
      and due_entries.deleted_at is null
      and due_entries.amount > 0
      and due_entries.amount <= 1000000
      and due_entries.order_id is null
      and due_entries.purchase_id is null
      [[and due_entries.shop_id in (
          select subscriptions.shop_id
          from subscriptions
          where case {{plan}}
              when 'Paid' then subscriptions.package in ('STANDARD', 'ADVANCED')
              when 'Trial' then subscriptions.package = 'FREE' and subscriptions.end_date >= date(now() + interval 6 hour)
              else subscriptions.package = 'FREE' and (subscriptions.end_date < date(now() + interval 6 hour) or subscriptions.end_date is null)
          end
      )]]
),
category_totals (category, this_amount, previous_amount) as (
    select
        amounts.category,
        sum(if(amounts.period = 'This period', amounts.amount, 0)),
        sum(if(amounts.period = 'Previous period', amounts.amount, 0))
    from amounts
    group by amounts.category
),
change_report (category, share_pct, change_points, previous_share_pct, amount_taka) as (
    select
        case category_totals.category when 'sales' then 'Sales' when 'expense' then 'Expense' else 'Due' end,
        round(100 * category_totals.this_amount / sum(category_totals.this_amount) over (), 1),
        round(100 * category_totals.this_amount / sum(category_totals.this_amount) over () - 100 * category_totals.previous_amount / sum(category_totals.previous_amount) over (), 1),
        round(100 * category_totals.previous_amount / sum(category_totals.previous_amount) over (), 1),
        round(category_totals.this_amount)
    from category_totals
)
select * from change_report order by field(category, 'Sales', 'Expense', 'Due')
