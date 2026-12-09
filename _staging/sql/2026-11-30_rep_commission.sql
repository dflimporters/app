-- Rep commission, shown live in My Numbers (/my-commission.html). Re-runnable.
--
-- The rules (confirmed by Scott 2026-11-30; there is one scheme):
--   Sales and Collections are assessed separately against each rep's own monthly target.
--     below 80% of target        nothing
--     80% up to (not incl.) 99%  tier rate (0.75%)  on the WHOLE amount achieved
--     99% up to 100%             base rate           on the whole amount achieved
--     above 100%                 base rate on the target + excess rate on the amount over it
--   Sales:       base 1.00%, excess 1.35%.   Collections: base 1.15%, excess 1.65%.
--   Collections are worked out ex-GCT (15%): target and collected cash are divided by 1.15 first.
--   Only reps on the plan: rep_commission_eligible. Seeded from role = 'rep'; key account, chain account
--   and category managers (and rep_management) are not on it. Flip a person with one row.
--
-- Numbers are the ones the rep already sees: sales from rep_dashboard_cache (the Home "MTD Revenue"
-- tile), collections from ar_month_summary (the finance Collections page), USD converted at the
-- month's frozen rate. Rates live in commission_plan, not in code.
--
-- Applied as migrations rep_commission, rep_commission_plan_in_payload and rep_commission_collections_detail.

create table if not exists public.commission_plan (
  component      text primary key check (component in ('sales','collections')),
  floor_pct      numeric not null,   -- below this achievement: nil
  tier_rate      numeric not null,   -- floor_pct .. full_from_pct, on the whole amount achieved
  full_from_pct  numeric not null,   -- from here up to 100%: base_rate on the whole amount achieved
  base_rate      numeric not null,   -- rate at 100%, and on the target when over it
  excess_rate    numeric not null,   -- on the amount above target
  gct_rate       numeric not null default 0,   -- stripped from target and actual first (collections: 0.15)
  note           text,
  updated_at     timestamptz not null default now()
);
alter table public.commission_plan enable row level security;
revoke all on public.commission_plan from anon, authenticated;

insert into public.commission_plan (component, floor_pct, tier_rate, full_from_pct, base_rate, excess_rate, gct_rate, note) values
  ('sales',       0.80, 0.0075, 0.99, 0.0100, 0.0135, 0,    'Total sales revenue'),
  ('collections', 0.80, 0.0075, 0.99, 0.0115, 0.0165, 0.15, 'Collected cash, ex-GCT')
on conflict (component) do update set
  floor_pct = excluded.floor_pct, tier_rate = excluded.tier_rate, full_from_pct = excluded.full_from_pct,
  base_rate = excluded.base_rate, excess_rate = excluded.excess_rate, gct_rate = excluded.gct_rate,
  note = excluded.note, updated_at = now();

create table if not exists public.rep_commission_eligible (
  rep_id     uuid primary key references public.reps(id) on delete cascade,
  eligible   boolean not null default true,
  note       text,
  updated_at timestamptz not null default now()
);
alter table public.rep_commission_eligible enable row level security;
revoke all on public.rep_commission_eligible from anon, authenticated;

insert into public.rep_commission_eligible (rep_id, note)
select r.id, 'role = rep (seeded 2026-11-30)'
from public.reps r
where r.role = 'rep' and r.active and r.salesperson_id is not null
on conflict (rep_id) do nothing;

-- Pure maths for one component. Internal: not callable from the client.
create or replace function public.commission_calc(p_component text, p_target numeric, p_actual numeric)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  pl   public.commission_plan%rowtype;
  t    numeric := coalesce(p_target, 0);
  a    numeric := coalesce(p_actual, 0);
  pct  numeric;
  band text;
  comm numeric := 0;
  nxt  jsonb := null;
  base jsonb;
begin
  select * into pl from public.commission_plan where component = p_component;
  if not found then raise exception 'no commission plan for %', p_component; end if;

  base := jsonb_build_object(
    'component', p_component, 'target', round(t, 2), 'actual', round(a, 2),
    'floor_pct', pl.floor_pct, 'tier_rate', pl.tier_rate, 'full_from_pct', pl.full_from_pct,
    'base_rate', pl.base_rate, 'excess_rate', pl.excess_rate);

  if t <= 0 then
    return base || jsonb_build_object('band', 'no_target', 'pct', null, 'commission', 0, 'next', null);
  end if;

  pct := a / t;
  if pct < pl.floor_pct then
    band := 'below';
    nxt := jsonb_build_object('pct', pl.floor_pct, 'amount_needed', round(pl.floor_pct * t - a, 2),
                              'commission_at', round(pl.tier_rate * pl.floor_pct * t, 2));
  elsif pct < pl.full_from_pct then
    band := 'tier';
    comm := pl.tier_rate * a;
    nxt := jsonb_build_object('pct', pl.full_from_pct, 'amount_needed', round(pl.full_from_pct * t - a, 2),
                              'commission_at', round(pl.base_rate * pl.full_from_pct * t, 2));
  elsif pct <= 1 then
    band := 'full';
    comm := pl.base_rate * a;
    if a < t then
      nxt := jsonb_build_object('pct', 1, 'amount_needed', round(t - a, 2), 'commission_at', round(pl.base_rate * t, 2));
    end if;
  else
    band := 'over';
    comm := pl.base_rate * t + pl.excess_rate * (a - t);
  end if;

  return base || jsonb_build_object('band', band, 'pct', round(pct, 6), 'commission', round(comm, 2), 'next', nxt);
end;
$$;
revoke all on function public.commission_calc(text, numeric, numeric) from public, anon, authenticated;

-- Who is asking, and are they on the plan? One place, used by both client-facing functions below.
-- A rep gets themselves; admin/manager may pass p_rep_code to look at a rep ("view as").
create or replace function public.commission_resolve_rep(p_rep_code text)
returns table (o_id uuid, o_name text, o_code text, o_eligible boolean, o_reason text)
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_uid uuid := auth.uid();
  v_rep public.reps%rowtype;
begin
  if v_uid is null then raise exception 'not signed in' using errcode = '28000'; end if;

  if nullif(p_rep_code, '') is not null then
    if not public.is_manager() then raise exception 'not allowed' using errcode = '42501'; end if;
    select * into v_rep from public.reps where salesperson_id = p_rep_code and active;
  else
    select r.* into v_rep from public.profiles p join public.reps r on r.id = p.rep_id
    where p.id = v_uid and p.active and r.active;
  end if;

  if not found then
    return query select null::uuid, null::text, null::text, false, 'no_roster'::text;
    return;
  end if;
  if not exists (select 1 from public.rep_commission_eligible e where e.rep_id = v_rep.id and e.eligible) then
    return query select v_rep.id, v_rep.name, v_rep.salesperson_id, false, 'not_on_plan'::text;
    return;
  end if;
  return query select v_rep.id, v_rep.name, v_rep.salesperson_id, true, null::text;
end;
$$;
revoke all on function public.commission_resolve_rep(text) from public, anon, authenticated;

-- One rep's live commission. Returns {eligible:false,...} for anyone not on the plan, so the client can hide it.
create or replace function public.get_my_commission(p_rep_code text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  x       record;
  v_month date := date_trunc('month', (now() at time zone 'America/Jamaica'))::date;
  v_gct   numeric;
  s       record;
  c       record;
  v_sales jsonb;
  v_coll  jsonb := null;
  v_synced timestamptz;
begin
  select * into x from public.commission_resolve_rep(p_rep_code);
  if not x.o_eligible then return jsonb_build_object('eligible', false, 'reason', x.o_reason); end if;

  -- Sales: exactly the Home tile's numbers.
  select monthly_target, monthly_actual, refreshed_at, pct_month_elapsed
    into s from public.rep_dashboard_cache where salesperson_id = x.o_code limit 1;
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

  return jsonb_build_object(
    'eligible', true,
    'rep', jsonb_build_object('name', x.o_name, 'code', x.o_code),
    'month', v_month,
    -- the rates themselves, so the page can show the ladder without hardcoding them
    'plan', (select jsonb_object_agg(p.component, to_jsonb(p) - 'note' - 'updated_at') from public.commission_plan p),
    'sales', v_sales,
    'collections', v_coll,
    'total_commission', round(coalesce((v_sales ->> 'commission')::numeric, 0) + coalesce((v_coll ->> 'commission')::numeric, 0), 2));
end;
$$;
revoke all on function public.get_my_commission(text) from public, anon;
grant execute on function public.get_my_commission(text) to authenticated;

-- The raw rows behind a rep's collections target, by customer: the frozen target documents plus the month's payment
-- lines, exactly what the finance Collections page (finance/collections.html, buildDetail) builds its per-customer
-- breakdown from, and /my-commission.html runs the same rules on them. It is a function, not a table read, because
-- cash on a rep's invoice can be tagged to ANOTHER rep's code (and is then that rep's under row-level security),
-- and the "on targeted" cap needs the invoice's frozen balance even when the invoice isn't the rep's own.
create or replace function public.get_my_collections_detail(p_rep_code text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  x       record;
  v_month date := date_trunc('month', (now() at time zone 'America/Jamaica'))::date;
  v_end   date;
  v_docs  jsonb;
  v_pays  jsonb;
begin
  select * into x from public.commission_resolve_rep(p_rep_code);
  if not x.o_eligible then return jsonb_build_object('eligible', false, 'reason', x.o_reason); end if;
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
revoke all on function public.get_my_collections_detail(text) from public, anon;
grant execute on function public.get_my_collections_detail(text) to authenticated;
