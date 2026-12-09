-- My Commission: count unapplied cash as collected. Re-runnable. Builds on 2026-11-30_rep_commission.sql and
-- 2026-11-30_rep_commission_months.sql.
--
-- "Unapplied cash" = payments received on account that accounts has not yet applied to an invoice. They are the
-- 'Payment' documents on the latest AR aging snapshot (ar_aging_rows, doc_type 'Payment', a credit balance), per rep.
-- The finance Collections page treats it as a switch ("Unapplied cash: Included") that is off by default; for commission
-- it is ON, because a rep must not lose out on cash the customer has already paid.
--
-- Which rows count for month M: the LATEST snapshot's unapplied payments whose payment date is on or before the end of M.
--   - This month: everything unapplied to date (the same figure the finance page shows when it is switched on).
--   - A previous month: only what was received by month end AND is still unapplied. Anything since applied to an invoice
--     already counts through ar_payments in the month it was paid, so there is no double count.
-- A rep's unapplied payments are grouped by the rep on the payment document (rep_code), like the finance page.
--
-- commission_plan.count_unapplied is the switch (collections row). Applied as migration rep_commission_unapplied.

alter table public.commission_plan add column if not exists count_unapplied boolean not null default false;
update public.commission_plan set count_unapplied = true where component = 'collections';

-- The unapplied payment documents behind a rep's number, for one month. Internal.
create or replace function public.commission_unapplied(p_rep_code text, p_month date)
returns table (customer_id text, customer_name text, ref_nbr text, doc_date date, currency text, amt_doc numeric, amt_jmd numeric)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select r.customer_id::text, r.customer_name::text, r.ref_nbr::text, r.doc_date::date, r.currency::text, (-r.balance_doc)::numeric, (-r.balance_jmd)::numeric
  from public.ar_aging_rows r
  where r.snapshot_id = (select s.id from public.ar_aging_snapshots s where s.status = 'complete' order by s.snapshot_date desc limit 1)
    and r.doc_type = 'Payment' and r.rep_code = p_rep_code
    and r.balance_jmd < 0
    and r.doc_date < (p_month + interval '1 month')::date
    and coalesce((select cp.count_unapplied from public.commission_plan cp where cp.component = 'collections'), false);
$$;
revoke all on function public.commission_unapplied(text, date) from public, anon, authenticated;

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
  v_months jsonb;
  v_unap  numeric := 0;
  v_coll_total numeric;
begin
  select * into x from public.commission_resolve_rep(p_rep_code);
  if not x.o_eligible then return jsonb_build_object('eligible', false, 'reason', x.o_reason); end if;
  v_month := public.commission_resolve_month(p_month);

  if v_month = v_cur then
    select monthly_target, monthly_actual, refreshed_at, pct_month_elapsed
      into s from public.rep_dashboard_cache where salesperson_id = x.o_code limit 1;
  else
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
    select coalesce(sum(u.amt_jmd), 0) into v_unap from public.commission_unapplied(x.o_code, v_month) u;
    v_coll_total := c.collected + v_unap;
    v_coll := public.commission_calc('collections', c.adj_target / (1 + v_gct), v_coll_total / (1 + v_gct))
      || jsonb_build_object(
           'gct_rate', v_gct,
           'target_gross', round(c.adj_target, 2), 'collected_gross', round(v_coll_total, 2),
           'unapplied', round(v_unap, 2),
           'start_target', round(c.start_target, 2), 'new_target', round(c.new_target, 2),
           'credits', round(c.credits, 2), 'discounts', round(c.discounts, 2), 'late', round(c.late, 2),
           'on_targeted', round(c.on_targeted, 2), 'other', round(c.other, 2),
           'synced_at', v_synced);
  end if;

  select coalesce(jsonb_agg(m order by m desc), '[]'::jsonb) into v_months
    from (select month m from public.ar_month_summary where month <= v_cur
          union select v_cur) q;

  return jsonb_build_object(
    'eligible', true,
    'rep', jsonb_build_object('name', x.o_name, 'code', x.o_code),
    'month', v_month,
    'is_current', v_month = v_cur,
    'months', v_months,
    'plan', (select jsonb_object_agg(p.component, to_jsonb(p) - 'note' - 'updated_at') from public.commission_plan p),
    'sales', v_sales,
    'collections', v_coll,
    'total_commission', round(coalesce((v_sales ->> 'commission')::numeric, 0) + coalesce((v_coll ->> 'commission')::numeric, 0), 2));
end;
$$;
revoke all on function public.get_my_commission(text, date) from public, anon;
grant execute on function public.get_my_commission(text, date) to authenticated;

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
  v_unap  jsonb;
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

  -- only when this rep actually has a collections target this month, so the list always ties to the headline
  select coalesce(jsonb_agg(to_jsonb(u)), '[]'::jsonb) into v_unap
    from public.commission_unapplied(x.o_code, v_month) u
   where exists (select 1 from public.ar_month_summary m where m.month = v_month and m.rep_code = x.o_code);

  return jsonb_build_object('eligible', true, 'month', v_month, 'rep', jsonb_build_object('name', x.o_name, 'code', x.o_code),
                            'docs', v_docs, 'pays', v_pays, 'unapplied', v_unap);
end;
$$;
revoke all on function public.get_my_collections_detail(text, date) from public, anon;
grant execute on function public.get_my_collections_detail(text, date) to authenticated;
