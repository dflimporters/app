-- 2026-12-01: per-store commission breakdown for the merch app.
-- Applied as migration merch_store_commission_breakdown.
--
-- calc_merch_store_commission(p_period): one row per (merchandiser, store) —
-- the same lines calculate_merchandiser_summary() sums (share, route-only
-- auto-qualify, 100% / 80% tiers). Internal: no client grants.
-- Verified 2026-12-01 for 202612: per-person sums match merchandiser_summary
-- for all 56 rows (J$20,164.38 total).
--
-- get_my_store_commission(p_period, p_name): the caller's own lines via
-- profiles.rep_id -> reps.name; p_name (another person) only for is_manager()
-- (admin "view as"). Feeds the tap-to-expand under "Commission earned so far".
--
-- NOTE: the tier formula is now in calc_merch_store_commission() AND
-- calculate_merchandiser_summary() (plus storeCommission() in
-- management/merch-dashboard.html). Change all of them together, or point
-- calculate_merchandiser_summary() at calc_merch_store_commission().

create or replace function public.calc_merch_store_commission(p_period text)
returns table(merchandiser_name text, customer_id text, target_amount numeric,
              actual_amount numeric, share numeric, commission numeric)
language sql stable security definer set search_path to 'public'
as $$
  with base as (
    select mm.merchandiser_name, mm.customer_id, sta.target_amount, ma.actual_amount,
      case when coalesce(sum(mm.commission_share) over (partition by mm.customer_id), 0) = 0
            and coalesce(ma.actual_amount,0) >= merch_route_only_threshold()
           then 1.0 / count(*) over (partition by mm.customer_id)
           else mm.commission_share end as share
    from merchandiser_map mm
    left join store_targets_actual sta on sta.customer_id = mm.customer_id and sta.period = p_period
    left join monthly_actuals ma on ma.customer_id = mm.customer_id and ma.period = p_period
  )
  select b.merchandiser_name, b.customer_id, b.target_amount, b.actual_amount, b.share,
    case
      when b.target_amount > 0 and coalesce(b.actual_amount,0) >= b.target_amount
        then (b.target_amount * 0.005 + (coalesce(b.actual_amount,0) - b.target_amount) * 0.0075) * b.share
      when b.target_amount > 0 and coalesce(b.actual_amount,0) >= b.target_amount * 0.8
        then coalesce(b.actual_amount,0) * 0.0025 * b.share
      else 0
    end
  from base b;
$$;
revoke all on function public.calc_merch_store_commission(text) from public, anon, authenticated;

create or replace function public.get_my_store_commission(p_period text, p_name text default null)
returns table(customer_id text, customer_name text, target_amount numeric,
              actual_amount numeric, achievement_pct numeric, share numeric, commission numeric)
language plpgsql stable security definer set search_path to 'public'
as $$
declare v_name text;
begin
  select r.name into v_name from profiles p join reps r on r.id = p.rep_id
   where p.id = auth.uid() and p.active;
  if p_name is not null and p_name is distinct from v_name then
    if not public.is_manager() then
      raise exception 'not authorised' using errcode = '42501';
    end if;
    v_name := p_name;
  end if;
  if v_name is null then return; end if;
  return query
  select c.customer_id,
    coalesce((select max(s.customer_name) from store_targets_actual s where s.customer_id = c.customer_id), c.customer_id),
    c.target_amount, c.actual_amount,
    case when c.target_amount > 0 then round(coalesce(c.actual_amount,0) / c.target_amount * 100, 1) end,
    c.share, round(c.commission, 2)
  from calc_merch_store_commission(p_period) c
  where c.merchandiser_name = v_name
  order by c.commission desc nulls last, 2;
end $$;
revoke all on function public.get_my_store_commission(text, text) from public, anon;
grant execute on function public.get_my_store_commission(text, text) to authenticated;

-- ── Follow-up, same day (migration store_commission_tl_access) ──
-- A TL may also read the lines of a BA on a team they lead (tl_led_ids), for
-- the per-BA "See stores & commission" on merch.html's TL screen.
-- Known gap: lines are live. For a closed month, actuals can move after the
-- payroll email recomputed merchandiser_summary on the 1st (202611: 7 people
-- differ, e.g. Ricardo Davis paid 25,639.51 vs 17,921.83 live on 1 Dec).
-- The page shows a note when the lines don't add up to the paid figure. A
-- snapshot table filled alongside merchandiser_summary would close it.
create or replace function public.get_my_store_commission(p_period text, p_name text default null)
returns table(customer_id text, customer_name text, target_amount numeric,
              actual_amount numeric, achievement_pct numeric, share numeric, commission numeric)
language plpgsql stable security definer set search_path to 'public'
as $$
declare v_me uuid; v_name text;
begin
  select r.id, r.name into v_me, v_name from profiles p join reps r on r.id = p.rep_id
   where p.id = auth.uid() and p.active;
  if p_name is not null and p_name is distinct from v_name then
    if not (public.is_manager() or (v_me is not null and exists (
          select 1 from reps b where b.name = p_name and b.active
             and b.team_lead_id = any(public.tl_led_ids(v_me))))) then
      raise exception 'not authorised' using errcode = '42501';
    end if;
    v_name := p_name;
  end if;
  if v_name is null then return; end if;
  return query
  select c.customer_id,
    coalesce((select max(s.customer_name) from store_targets_actual s where s.customer_id = c.customer_id), c.customer_id),
    c.target_amount, c.actual_amount,
    case when c.target_amount > 0 then round(coalesce(c.actual_amount,0) / c.target_amount * 100, 1) end,
    c.share, round(c.commission, 2)
  from calc_merch_store_commission(p_period) c
  where c.merchandiser_name = v_name
  order by c.commission desc nulls last, 2;
end $$;
revoke all on function public.get_my_store_commission(text, text) from public, anon;
grant execute on function public.get_my_store_commission(text, text) to authenticated;

-- ── Snapshot (migration merch_store_commission_snapshot, approved 2026-12-01) ──
-- merch_store_commission_lines holds the per-store lines as of each
-- calculate_merchandiser_summary() run (statement trigger on
-- merchandiser_summary, same transaction, errors swallowed with a warning so
-- it can never fail payroll). get_my_store_commission() now reads it and
-- falls back to the live calc only for a period with no snapshot (202611,
-- which closed before this existed). Tested in a rolled-back block on
-- 202612: 499 lines, 0 of 56 people mismatched.
create table if not exists public.merch_store_commission_lines (
  period text not null,
  merchandiser_name text not null,
  customer_id text not null,
  target_amount numeric,
  actual_amount numeric,
  share numeric,
  commission numeric,
  calculated_at timestamptz not null default now(),
  primary key (period, merchandiser_name, customer_id)
);
alter table public.merch_store_commission_lines enable row level security;
revoke all on public.merch_store_commission_lines from anon, authenticated;

create or replace function public.snapshot_merch_store_commission()
returns trigger language plpgsql security definer set search_path to 'public'
as $$
declare v_period text;
begin
  for v_period in select distinct period from new_rows loop
    begin
      delete from merch_store_commission_lines where period = v_period;
      insert into merch_store_commission_lines
        (period, merchandiser_name, customer_id, target_amount, actual_amount, share, commission)
      select v_period, c.merchandiser_name, c.customer_id, c.target_amount, c.actual_amount, c.share, c.commission
      from calc_merch_store_commission(v_period) c;
    exception when others then
      raise warning 'store commission snapshot failed for %: %', v_period, sqlerrm;
    end;
  end loop;
  return null;
end $$;
revoke all on function public.snapshot_merch_store_commission() from public, anon, authenticated;

drop trigger if exists merchandiser_summary_snapshot_lines on public.merchandiser_summary;
create trigger merchandiser_summary_snapshot_lines
  after insert on public.merchandiser_summary
  referencing new table as new_rows
  for each statement execute function public.snapshot_merch_store_commission();

create or replace function public.get_my_store_commission(p_period text, p_name text default null)
returns table(customer_id text, customer_name text, target_amount numeric,
              actual_amount numeric, achievement_pct numeric, share numeric, commission numeric)
language plpgsql stable security definer set search_path to 'public'
as $$
declare v_me uuid; v_name text;
begin
  select r.id, r.name into v_me, v_name from profiles p join reps r on r.id = p.rep_id
   where p.id = auth.uid() and p.active;
  if p_name is not null and p_name is distinct from v_name then
    if not (public.is_manager() or (v_me is not null and exists (
          select 1 from reps b where b.name = p_name and b.active
             and b.team_lead_id = any(public.tl_led_ids(v_me))))) then
      raise exception 'not authorised' using errcode = '42501';
    end if;
    v_name := p_name;
  end if;
  if v_name is null then return; end if;
  return query
  with lines as (
    select l.customer_id, l.target_amount, l.actual_amount, l.share, l.commission
      from merch_store_commission_lines l
     where l.period = p_period and l.merchandiser_name = v_name
    union all
    select c.customer_id, c.target_amount, c.actual_amount, c.share, c.commission
      from calc_merch_store_commission(p_period) c
     where c.merchandiser_name = v_name
       and not exists (select 1 from merch_store_commission_lines s where s.period = p_period)
  )
  select l.customer_id,
    coalesce((select max(s.customer_name) from store_targets_actual s where s.customer_id = l.customer_id), l.customer_id),
    l.target_amount, l.actual_amount,
    case when l.target_amount > 0 then round(coalesce(l.actual_amount,0) / l.target_amount * 100, 1) end,
    l.share, round(l.commission, 2)
  from lines l
  order by l.commission desc nulls last, 2;
end $$;
revoke all on function public.get_my_store_commission(text, text) from public, anon;
grant execute on function public.get_my_store_commission(text, text) to authenticated;
