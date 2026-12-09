-- My Commission: look back at a previous month. Re-runnable. Builds on 2026-11-30_rep_commission.sql.
--
-- Commission is paid the month after, and a month's figures keep moving for the first days of the next one (late
-- payments, credit memos, late invoices), so reps need the month's *final* numbers after the month turns.
--
--   collections  ar_month_summary / ar_month_target_docs_mat already hold every month that has an ar_month_targets
--                snapshot, and ar_month_summary is a live view over ar_payments, so a late-posted payment moves it.
--   sales        rep_dashboard_cache only ever holds the current month, so a previous month is recomputed from
--                invoiced_items (financial_period) against budget_2026 with the SAME rules refresh_rep_cache_only uses
--                (credit memos negative, 'Kimberly Brown' rolled into 'Oniel Carby'). The current month still reads
--                the cache so it keeps matching the Home tile.
--
-- Months offered = months present in ar_month_summary, never a future month.
-- Both client functions gain p_month (any date in the month; null = this month). Applied as migration
-- rep_commission_previous_month.

drop function if exists public.get_my_commission(text);
drop function if exists public.get_my_collections_detail(text);

-- Validates a requested month and returns its first day. Internal.
create or replace function public.commission_resolve_month(p_month date)
returns date
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_cur date := date_trunc('month', (now() at time zone 'America/Jamaica'))::date;
  v_m   date;
begin
  if p_month is null then return v_cur; end if;
  v_m := date_trunc('month', p_month)::date;
  if v_m = v_cur then return v_cur; end if;
  if v_m > v_cur or not exists (select 1 from public.ar_month_summary s where s.month = v_m) then
    raise exception 'month not available' using errcode = '22023';
  end if;
  return v_m;
end;
$$;
revoke all on function public.commission_resolve_month(date) from public, anon, authenticated;

create or replace function public.get_my_commission(p_rep_code text default null, p_month date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  x       record;
  v_cur   date := date_trunc('month', (now() at time zone 'America/Jamaica'))::date;
  v_month date;
  v_gct   numeric;
  s       record;
  c       record;
  v_sales jsonb;
  v_coll  jsonb := null;
  v_synced timestamptz;
  v_alias text;
  v_months jsonb;
begin
  select * into x from public.commission_resolve_rep(p_rep_code);
  if not x.o_eligible then return jsonb_build_object('eligible', false, 'reason', x.o_reason); end if;
  v_month := public.commission_resolve_month(p_month);

  -- Sales
  if v_month = v_cur then
    -- exactly the Home tile's numbers
    select monthly_target, monthly_actual, refreshed_at, pct_month_elapsed
      into s from public.rep_dashboard_cache where salesperson_id = x.o_code limit 1;
  else
    -- a previous month, recomputed live from invoices (same rules as refresh_rep_cache_only)
    select
      (select sum(b.budget) from public.budget_2026 b
        where b.month_number = extract(month from v_month)::int
          and (case when b.salesperson = 'Kimberly Brown' then 'Oniel Carby' else b.salesperson end) = x.o_name) as monthly_target,
      (select sum(case when i.doc_type = 'Credit Memo' then -abs(i.ext_amount) else i.ext_amount end)
         from public.invoiced_items i
        where i.financial_period = to_char(v_month, 'YYYYMM')
          and (case when i.salesperson = 'Kimberly Brown' then 'Oniel Carby' else i.salesperson end) = x.o_name) as monthly_actual,
      now() as refreshed_at, null::numeric as pct_month_elapsed
      into s;
  end if;
  v_sales := public.commission_calc('sales', s.monthly_target, s.monthly_actual)
             || jsonb_build_object('refreshed_at', s.refreshed_at, 'pct_month_elapsed', s.pct_month_elapsed);

  -- Collections: the finance Collections page's numbers, in JMD (USD at the frozen rate).
  select count(*) n,
         coalesce(sum(target * rate), 0)                  start_target,
         coalesce(sum(new_target * rate), 0)              new_target,
         coalesce(sum((credit_adj + wo_adj) * rate), 0)   credits,
         coalesce(sum(small_adj * rate), 0)               discounts,
         coalesce(sum(late_adj * rate), 0)                late,
         coalesce(sum(adjusted_target * rate), 0)         adj_target,
         coalesce(sum(actual_targeted * rate), 0)         on_targeted,
         coalesce(sum(actual_other * rate), 0)            other,
         coalesce(sum(actual_total * rate), 0)            collected
    into c
    from public.ar_month_summary where month = v_month and rep_code = x.o_code;

  select max(finished_at) into v_synced from public.ar_payments_sync_log where finished_at is not null;

  if c.n > 0 then
    select gct_rate into v_gct from public.commission_plan where component = 'collections';
    v_coll := public.commission_calc('collections', c.adj_target / (1 + v_gct), c.collected / (1 + v_gct))
      || jsonb_build_object(
           'gct_rate', v_gct,
           'target_gross', round(c.adj_target, 2), 'collected_gross', round(c.collected, 2),
           'start_target', round(c.start_target, 2), 'new_target', round(c.new_target, 2),
           'credits', round(c.credits, 2), 'discounts', round(c.discounts, 2), 'late', round(c.late, 2),
           'on_targeted', round(c.on_targeted, 2), 'other', round(c.other, 2),
           'synced_at', v_synced);
  end if;

  select coalesce(jsonb_agg(m order by m desc), '[]'::jsonb) into v_months
    from (select month m from public.ar_month_summary where month <= v_cur
          union select v_cur) q;   -- this month is always offered, even before its first AR snapshot exists

  return jsonb_build_object(
    'eligible', true,
    'rep', jsonb_build_object('name', x.o_name, 'code', x.o_code),
    'month', v_month,
    'is_current', v_month = v_cur,
    'months', v_months,
    -- the rates themselves, so the page can show the ladder without hardcoding them
    'plan', (select jsonb_object_agg(p.component, to_jsonb(p) - 'note' - 'updated_at') from public.commission_plan p),
    'sales', v_sales,
    'collections', v_coll,
    'total_commission', round(coalesce((v_sales ->> 'commission')::numeric, 0) + coalesce((v_coll ->> 'commission')::numeric, 0), 2));
end;
$$;
revoke all on function public.get_my_commission(text, date) from public, anon;
grant execute on function public.get_my_commission(text, date) to authenticated;

-- Per-customer rows behind the collections target, for the chosen month (see 2026-11-30_rep_commission.sql).
create or replace function public.get_my_collections_detail(p_rep_code text default null, p_month date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  x       record;
  v_month date;
  v_end   date;
  v_docs  jsonb;
  v_pays  jsonb;
begin
  select * into x from public.commission_resolve_rep(p_rep_code);
  if not x.o_eligible then return jsonb_build_object('eligible', false, 'reason', x.o_reason); end if;
  v_month := public.commission_resolve_month(p_month);
  v_end := (v_month + interval '1 month')::date;

  with mydocs as materialized (
         select * from public.ar_month_target_docs_mat where month = v_month and rep_code = x.o_code),
       pays as materialized (
         select p.payment_type, p.payment_ref, p.payment_date, p.invoice_ref, p.applied_amount, p.currency,
                p.customer_id, p.customer_name, p.rep_code
         from public.ar_payments p
         where not p.is_missing and p.payment_date >= v_month and p.payment_date < v_end
           and p.payment_type in ('Payment', 'Voided Payment', 'Prepayment', 'Credit Memo', 'Balance WO')
           and (p.rep_code = x.o_code or p.invoice_ref in (select ref_nbr from mydocs))),
       extra as (
         select d.* from public.ar_month_target_docs_mat d
         where d.month = v_month and d.doc_type = 'Invoice' and d.rep_code is distinct from x.o_code
           and d.ref_nbr in (select invoice_ref from pays))
  select (select coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) from (
            select doc_type, ref_nbr, customer_id, customer_name, rep_code, currency, due_date, source, bal, late_adj, small_adj from mydocs
            union all
            select doc_type, ref_nbr, customer_id, customer_name, rep_code, currency, due_date, source, bal, late_adj, small_adj from extra) t),
         (select coalesce(jsonb_agg(to_jsonb(p)), '[]'::jsonb) from pays p)
    into v_docs, v_pays;

  return jsonb_build_object('eligible', true, 'month', v_month, 'rep', jsonb_build_object('name', x.o_name, 'code', x.o_code),
                            'docs', v_docs, 'pays', v_pays);
end;
$$;
revoke all on function public.get_my_collections_detail(text, date) from public, anon;
grant execute on function public.get_my_collections_detail(text, date) to authenticated;
