-- DFL Sales Centre: year-to-date figures for the Today card (Month / Year toggle).
-- Read-only, Scott only (same gate as the other sales_hub_* functions). Applied 2026-12-23.
-- Returns, for the current calendar year: each month's target (budget_2026) and sales (invoiced_items, company rules),
-- last year's sales by month, and last year's sales to the same day (month to date and year to date).
-- The page adds the current month's live figures (sales, target, projection) from the Pulse part, so this only has to be right for
-- the months before it and for last year.
create or replace function public.sales_hub_ytd(p jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_today date := (now() at time zone 'America/Jamaica')::date;
  v_yr    int  := extract(year from (now() at time zone 'America/Jamaica'))::int;
  v_cm    int  := extract(month from (now() at time zone 'America/Jamaica'))::int;
  v_ly    date;
  v_out   jsonb;
begin
  if not public.is_price_approver() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  v_ly := (v_today - interval '1 year')::date;

  with s as (
    select extract(year from invoice_date)::int as y, extract(month from invoice_date)::int as m,
           sum(ext_amount) as v,
           sum(ext_amount) filter (where invoice_date <= v_ly) as v_same_day
    from public.invoiced_items
    where invoice_date >= make_date(v_yr - 1, 1, 1) and invoice_date <= v_today
      and tran_type in ('INV', 'CRM', 'DRM')
      and (invoice_status not in ('Voided', 'Rejected') or invoice_status is null)
      and customer_id not in ('C000007259', 'C000009702')
    group by 1, 2
  ), b as (
    select month_number as m, sum(budget) as v from public.budget_2026 group by 1
  )
  select jsonb_build_object(
    'yr', v_yr, 'cm', v_cm, 'as_at', v_today,
    'months', (select jsonb_agg(jsonb_build_object(
        'm', g.m,
        'target', round(coalesce((select v from b where b.m = g.m), 0)),
        'sales',  round(coalesce((select v from s where s.y = v_yr and s.m = g.m), 0)),
        'ly',     round(coalesce((select v from s where s.y = v_yr - 1 and s.m = g.m), 0))) order by g.m)
      from generate_series(1, 12) g(m)),
    'ly_mtd', round(coalesce((select v_same_day from s where s.y = v_yr - 1 and s.m = v_cm), 0)),
    'ly_ytd', round(coalesce((select sum(v_same_day) from s where s.y = v_yr - 1), 0))
  ) into v_out;
  return v_out;
end;
$$;
revoke all on function public.sales_hub_ytd(jsonb) from public, anon;
grant execute on function public.sales_hub_ytd(jsonb) to authenticated;
