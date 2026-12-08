-- Category Manager Dashboard: read-only cache tables + one refresh function.
-- Same pattern as the cat_* caches: the page reads these with the portal's anon key, so every table
-- gets a SELECT policy for anon/authenticated and nothing else. Nothing here writes to Acumatica.
-- Open orders are NOT cached: the page reads so_ordered_items directly (it is synced every 5 minutes).
--
-- Rules (same as the Category Hub): INV, CRM and DRM only; Voided/Rejected invoices dropped; the two USD
-- accounts C000007259 and C000009702 excluded; item classes '0', 'Z-NONSTOCK', 'SALES', null and MEZ* are not
-- categories; STAT* folds to STAT; salesperson codes normalised; area and Key/Chain segment come from customers.

create table if not exists cmd_meta (id int primary key, refreshed_at timestamptz, maxdate date, wd_total int, wd_elapsed int);
create table if not exists cmd_cm (manager text, cls text, sort int);
create table if not exists cmd_month (c text, ym int, rev numeric, gp numeric, qty numeric, buyers int, ret_rev numeric, neg_rev numeric, neg_gp numeric);
create table if not exists cmd_dim_month (dim text, c text, k text, ym int, rev numeric, gp numeric);
create table if not exists cmd_week (c text, wk date, rev numeric, gp numeric, neg_rev numeric);
create table if not exists cmd_cust (cid text, cn text, c text, seg text, area text, rep text, ytd numeric, lytd numeric, d90 numeric, ly90 numeric, d30 numeric, ly30 numeric, gp_ytd numeric, gp_lytd numeric, gp_d90 numeric, ret_ytd numeric, last_sale date);
create table if not exists cmd_sku (sku text, d text, c text, status text, oh numeric, avg_cost numeric, list_price numeric, last_sale date, first_sale date,
  ytd_rev numeric, ly_rev numeric, ytd_qty numeric, ly_qty numeric, ytd_gp numeric, ly_gp numeric, d90_rev numeric, q13 numeric, q4 numeric,
  buyers_ytd int, buyers_ly int, oos_days int, snap_days int, open_qty numeric, bo_qty numeric,
  ret_ytd numeric, ret_ytd_qty numeric, ret_ly numeric, ret_d90 numeric, losers jsonb);
create table if not exists cmd_sku_month (sku text, ym int, rev numeric, gp numeric, qty numeric);
create table if not exists cmd_slip (ref text, dt date, cid text, cn text, c text, sku text, d text, qty numeric, price numeric, cost numeric, rev numeric, gp numeric, rep text, area text, seg text);
create table if not exists cmd_ret_line (ref text, dt date, cid text, cn text, c text, sku text, d text, qty numeric, amt numeric, rep text, area text, seg text);
create table if not exists cmd_budget (c text, month_number int, budget numeric);
create table if not exists cmd_mtd (c text, rev numeric, gp numeric, ly_rev numeric, ly_gp numeric, ly_full_rev numeric, ly_full_gp numeric);

do $$
declare t text;
begin
  foreach t in array array['cmd_meta','cmd_cm','cmd_month','cmd_dim_month','cmd_week','cmd_cust','cmd_sku','cmd_sku_month','cmd_slip','cmd_ret_line','cmd_budget','cmd_mtd'] loop
    execute format('alter table %I enable row level security', t);
    if not exists (select 1 from pg_policies where schemaname='public' and tablename=t and policyname='anon_read_'||t) then
      execute format('create policy %I on %I for select to anon, authenticated using (true)', 'anon_read_'||t, t);
    end if;
  end loop;
end $$;

create or replace function cmd_refresh() returns void
language plpgsql security definer set search_path = public as $fn$
declare
  v_m   date;  -- latest invoice date in the data (treated as "today")
  v_ys  date;  -- start of this year
  v_lm  date;  -- same day last year
  v_lys date;  -- start of last year
  v_ms  date;  -- start of this month
  v_lms date;  -- start of the same month last year
  v_lme date;  -- end of the same month last year
begin
  set local statement_timeout = '300s';
  select max(invoice_date)::date into v_m from invoiced_items where tran_type in ('INV','CRM','DRM');
  v_ys := date_trunc('year', v_m)::date;  v_lm := (v_m - interval '1 year')::date;  v_lys := (v_ys - interval '1 year')::date;
  v_ms := date_trunc('month', v_m)::date; v_lms := (v_ms - interval '1 year')::date; v_lme := (v_lms + interval '1 month' - interval '1 day')::date;

  create temp table cmd_b on commit drop as
  select i.customer_id cid, i.customer_name cn,
         case when i.item_class like 'STAT%' then 'STAT' else i.item_class end c,
         i.inventory_id sku, i.description d, i.tran_type tt, i.reference_number ref, i.invoice_date::date dt,
         (extract(year from i.invoice_date)*100 + extract(month from i.invoice_date))::int ym,
         i.ext_amount a, i.ext_profit p, i.quantity q, i.unit_price up, i.unit_cost uc,
         case i.salesperson when 'Kimberly Brown' then 'Oniel Carby' when 'Shallet Marsh.' then 'Shallet Marsh' when 'SHALLET ROUTE SALES' then 'Shallet Marsh'
              when 'Tashelle Wilson' then 'Phobea Whorms' when '0' then 'Unassigned' else coalesce(i.salesperson,'Unassigned') end r,
         coalesce(cu.area,'Unassigned') ar, coalesce(cu.segment,'General') seg
  from invoiced_items i left join customers cu on cu.customer_id = i.customer_id
  where i.tran_type in ('INV','CRM','DRM') and (i.invoice_status not in ('Voided','Rejected') or i.invoice_status is null)
    and i.customer_id not in ('C000007259','C000009702') and i.invoice_date >= v_lys
    and i.item_class is not null and i.item_class not in ('0','Z-NONSTOCK','SALES') and i.item_class not like 'MEZ%';
  create index on cmd_b (c); create index on cmd_b (sku); create index on cmd_b (cid);

  delete from cmd_meta; delete from cmd_cm; delete from cmd_month; delete from cmd_dim_month; delete from cmd_week; delete from cmd_cust; delete from cmd_sku;
  delete from cmd_sku_month; delete from cmd_slip; delete from cmd_ret_line; delete from cmd_budget; delete from cmd_mtd;

  insert into cmd_meta select 1, now(), v_m, w.total_working_days, w.working_days_elapsed
    from (select 1) x left join working_days_calendar w on w.year = extract(year from v_m) and w.month_number = extract(month from v_m);

  insert into cmd_cm select distinct manager, case when cls like 'STAT%' then 'STAT' else cls end, sort from ea_cm_groups where cls not like 'MEZ%';

  insert into cmd_month
  select c, ym, sum(a), sum(p), sum(q), count(distinct cid) filter (where tt='INV'), sum(a) filter (where tt='CRM'),
         sum(a) filter (where tt='INV' and p < 0), sum(p) filter (where tt='INV' and p < 0)
  from cmd_b group by c, ym;

  insert into cmd_dim_month select 'area', c, ar, ym, sum(a), sum(p) from cmd_b group by c, ar, ym;
  insert into cmd_dim_month select 'rep',  c, r,  ym, sum(a), sum(p) from cmd_b group by c, r, ym;
  insert into cmd_dim_month select 'seg',  c, seg, ym, sum(a), sum(p) from cmd_b group by c, seg, ym;

  insert into cmd_week select c, date_trunc('week', dt)::date, sum(a), sum(p), sum(a) filter (where tt='INV' and p < 0)
  from cmd_b where dt >= v_m - 371 group by 1, 2;

  -- customers: anyone with J$100K+ in a category (either year), plus every Key and Chain customer with sales
  insert into cmd_cust
  with cr as (select cid, r, sum(a) v from cmd_b where dt >= v_lys group by 1, 2),
       dr as (select distinct on (cid) cid, r from cr order by cid, v desc),
       g as (select cid, c, max(cn) cn, max(seg) seg, max(ar) ar,
               sum(a) filter (where dt >= v_ys) ytd, sum(a) filter (where dt >= v_lys and dt <= v_lm) lytd,
               sum(a) filter (where dt > v_m - 90) d90, sum(a) filter (where dt > v_lm - 90 and dt <= v_lm) ly90,
               sum(a) filter (where dt > v_m - 30) d30, sum(a) filter (where dt > v_lm - 30 and dt <= v_lm) ly30,
               sum(p) filter (where dt >= v_ys) gp_ytd, sum(p) filter (where dt >= v_lys and dt <= v_lm) gp_lytd,
               sum(p) filter (where dt > v_m - 90) gp_d90, sum(a) filter (where tt = 'CRM' and dt >= v_ys) ret_ytd,
               max(dt) filter (where tt = 'INV') last_sale
             from cmd_b group by cid, c)
  select g.cid, g.cn, g.c, g.seg, g.ar, dr.r, ytd, lytd, d90, ly90, d30, ly30, gp_ytd, gp_lytd, gp_d90, ret_ytd, last_sale
  from g join dr using (cid)
  where greatest(coalesce(ytd,0), coalesce(lytd,0)) >= 100000 or (g.seg in ('Key','Chain') and (coalesce(ytd,0) <> 0 or coalesce(lytd,0) <> 0));

  -- SKUs: everything sold since the start of last year plus everything with stock on hand
  insert into cmd_sku
  with st as (select inventory_id sku, max(description) d, max(item_status) status, sum(on_hand) oh, max(avg_cost) avg_cost, max(default_price) list_price,
                     max(case when item_class like 'STAT%' then 'STAT' else item_class end) c
              from stock_items_raw group by 1),
       ls as (select inventory_id sku, max(invoice_date)::date last_sale from invoiced_items where tran_type = 'INV' and ext_amount > 0 group by 1),
       oo as (select inventory_id sku, sum(open_qty) filter (where open_qty > 0) open_qty, sum(open_qty) filter (where order_status = 'Back Order' and open_qty > 0) bo_qty
              from so_ordered_items where order_type = 'SO' and order_status in ('Open','Back Order','Shipping','On Hold','Credit Hold') group by 1),
       sn as (select inventory_id sku, count(*) filter (where is_out_of_stock) oos_days, count(*) snap_days from stock_snapshots where snapshot_date > v_m - 90 group by 1),
       sc as (select sku, cn, ytd - lytd delta from (
                select sku, cid, max(cn) cn, coalesce(sum(a) filter (where dt >= v_ys),0) ytd, coalesce(sum(a) filter (where dt >= v_lys and dt <= v_lm),0) lytd
                from cmd_b where tt = 'INV' group by sku, cid) z),
       lo as (select sku, jsonb_agg(jsonb_build_array(cn, round(delta))) losers from (
                select sku, cn, delta, row_number() over (partition by sku order by delta) rk from sc where delta < 0) z where rk <= 3 group by sku),
       s as (select sku, max(d) d, max(c) c, min(dt) first_sale_b,
               sum(a) filter (where dt >= v_ys) ytd_rev, sum(a) filter (where dt >= v_lys and dt <= v_lm) ly_rev,
               sum(q) filter (where tt = 'INV' and dt >= v_ys) ytd_qty, sum(q) filter (where tt = 'INV' and dt >= v_lys and dt <= v_lm) ly_qty,
               sum(p) filter (where dt >= v_ys) ytd_gp, sum(p) filter (where dt >= v_lys and dt <= v_lm) ly_gp,
               sum(a) filter (where dt > v_m - 90) d90_rev, sum(q) filter (where tt = 'INV' and dt > v_m - 91) q13, sum(q) filter (where tt = 'INV' and dt > v_m - 28) q4,
               count(distinct cid) filter (where tt = 'INV' and a > 0 and dt >= v_ys) buyers_ytd, count(distinct cid) filter (where tt = 'INV' and a > 0 and dt >= v_lys and dt <= v_lm) buyers_ly,
               sum(a) filter (where tt = 'CRM' and dt >= v_ys) ret_ytd, -sum(q) filter (where tt = 'CRM' and dt >= v_ys) ret_ytd_qty,
               sum(a) filter (where tt = 'CRM' and dt >= v_lys and dt <= v_lm) ret_ly, sum(a) filter (where tt = 'CRM' and dt > v_m - 90) ret_d90
             from cmd_b group by sku)
  select coalesce(s.sku, st.sku), coalesce(s.d, st.d), coalesce(s.c, st.c), st.status, st.oh, st.avg_cost, st.list_price, ls.last_sale,
         case when ls.last_sale is not null and s.first_sale_b >= v_lys and s.ytd_rev is not null and s.ly_rev is null then s.first_sale_b end,
         s.ytd_rev, s.ly_rev, s.ytd_qty, s.ly_qty, s.ytd_gp, s.ly_gp, s.d90_rev, s.q13, s.q4, s.buyers_ytd, s.buyers_ly,
         sn.oos_days, sn.snap_days, oo.open_qty, oo.bo_qty, s.ret_ytd, s.ret_ytd_qty, s.ret_ly, s.ret_d90, lo.losers
  from s full join st on st.sku = s.sku
  left join ls on ls.sku = coalesce(s.sku, st.sku) left join oo on oo.sku = coalesce(s.sku, st.sku)
  left join sn on sn.sku = coalesce(s.sku, st.sku) left join lo on lo.sku = coalesce(s.sku, st.sku)
  where coalesce(s.c, st.c) is not null and coalesce(s.c, st.c) not in ('0','Z-NONSTOCK','SALES') and coalesce(s.c, st.c) not like 'MEZ%'
    and (s.sku is not null or coalesce(st.oh, 0) > 0);

  insert into cmd_sku_month select sku, ym, sum(a), sum(p), sum(q) from cmd_b group by sku, ym;

  -- invoiced in the last 60 days at under 20% GP or below cost (the page filters to the threshold the manager picks)
  insert into cmd_slip select ref, dt, cid, cn, c, sku, d, q, up, uc, a, p, r, ar, seg from cmd_b where tt = 'INV' and dt > v_m - 60 and a > 0 and p / a < 0.20;

  -- credit memos of J$20K+ in the last 120 days
  insert into cmd_ret_line select ref, dt, cid, cn, c, sku, d, -q, -a, r, ar, seg from cmd_b where tt = 'CRM' and dt > v_m - 120 and a <= -20000;

  insert into cmd_budget select case when item_class like 'STAT%' then 'STAT' else item_class end, month_number, sum(budget)
  from budget_2026 where item_class is not null and item_class not in ('0','Z-NONSTOCK','SALES') and item_class not like 'MEZ%' group by 1, 2;

  insert into cmd_mtd select c, sum(a) filter (where dt >= v_ms), sum(p) filter (where dt >= v_ms),
         sum(a) filter (where dt >= v_lms and dt <= v_lm), sum(p) filter (where dt >= v_lms and dt <= v_lm),
         sum(a) filter (where dt >= v_lms and dt <= v_lme), sum(p) filter (where dt >= v_lms and dt <= v_lme)
  from cmd_b group by c;
end
$fn$;

revoke all on function cmd_refresh() from public, anon, authenticated;
grant execute on function cmd_refresh() to service_role;

-- To run it once after applying:   select cmd_refresh();
-- To keep it fresh (hourly 6am-6pm Jamaica time = 11:00-23:00 UTC), once the first run has been checked:
--   select cron.schedule('cmd-refresh', '0 11-23 * * *', $$select cmd_refresh()$$);
