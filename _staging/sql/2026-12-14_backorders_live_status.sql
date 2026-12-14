-- My Back Orders: show each decided order's LIVE Acumatica status and its lines (Scott, 14 Dec 2026).
-- Why: a rep reopened Sophia's Limited (213172) on 11 Dec and Acumatica did open it, then an overnight process put it back to
-- Back Order. The page kept saying "Reopened" because it only knew the rep's answer. Each 'done' row now also carries:
--   status     = sales_orders.status right now (Acumatica, synced every few minutes)
--   status_at  = when that status was last synced (Jamaica time)
--   items      = the lines that were owed (open_qty > 0): [{desc, owed}], for the drop-down on the Decided card
-- Only the 'done' block changed; everything else in the function is as it was (2026-12-11_backorders_cover.sql).
create or replace function public.rep_my_backorders(p_rep text default null)
 returns json
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare v_me text; v_rep text; v_out json;
begin
  select p.full_name into v_me from profiles p where p.id = auth.uid() and p.active;
  if v_me is null then raise exception 'not allowed' using errcode = '42501'; end if;
  v_rep := coalesce(nullif(p_rep, ''), v_me);
  if v_rep <> v_me and not public.ss_hub_rep_access(v_rep) and not public.backorder_cover_access(v_rep) then raise exception 'not allowed' using errcode = '42501'; end if;
  with mine as (
    select distinct c.customer_id from ss_hub_support s, lateral public.ss_hub_customers(s.support) c
    where v_rep = any (s.reps) and c.rep = v_rep),
  bo as (
    select o.order_nbr, o.customer, o.order_date from sales_orders o
    where o.order_type = 'SO' and o.status = 'Back Order' and o.acumatica_missing_at is null and o.order_date >= current_date - 90
      and o.customer in (select customer_id from mine)
      and not exists (select 1 from ss_backorder_acu a where a.nbr = o.order_nbr and a.env = 'live' and a.state = 'done')),
  dem as (
    select i.inventory_id, sum(i.open_qty) q
    from so_ordered_items i join sales_orders o on o.order_nbr = i.order_nbr and o.order_type = i.order_type
    where i.order_type = 'SO' and o.order_type = 'SO' and o.status = 'Back Order' and o.acumatica_missing_at is null
      and o.order_date >= current_date - 90 and i.open_qty > 0
      and not exists (select 1 from ss_backorder_acu a where a.nbr = o.order_nbr and a.env = 'live' and a.state = 'done')
    group by i.inventory_id),
  ln as (
    select b.order_nbr, b.customer, b.order_date, i.inventory_id, i.line_description, i.open_qty, i.qty_on_hand, i.unit_price
    from so_ordered_items i join bo b on b.order_nbr = i.order_nbr where i.order_type = 'SO' and i.open_qty > 0),
  it as (
    select l.*, nx.order_nbr newer, iv.d invd, (select d.q from dem d where d.inventory_id = l.inventory_id) demand
    from ln l
    left join lateral (select x.order_nbr from so_ordered_items y join sales_orders x on x.order_nbr = y.order_nbr and x.order_type = y.order_type
                       where y.inventory_id = l.inventory_id and x.customer = l.customer and x.order_type = 'SO' and x.order_nbr <> l.order_nbr
                         and x.order_date >= l.order_date and x.status not in ('Back Order') and x.status not ilike 'cancel%' and x.acumatica_missing_at is null
                       order by x.order_date desc, x.order_nbr desc limit 1) nx on true
    left join lateral (select max(ii.invoice_date) d from invoiced_items ii
                       where ii.customer_id = l.customer and ii.inventory_id = l.inventory_id and ii.invoice_date >= l.order_date and ii.tran_type = 'INV'
                         and (ii.invoice_status not in ('Voided','Rejected') or ii.invoice_status is null)) iv on true)
  select json_build_object('rep', v_rep, 'me', v_me, 'built', now(),
    'mode', (select s.v from ss_acu_settings s where s.k = 'backorder_mode'),
    'done', coalesce((select json_agg(d order by d.at desc) from (
      select a.nbr, o.customer c, (select customer_name from customers cu where cu.customer_id = o.customer) name, a.decision, a.by_name,
             to_char(a.at at time zone 'America/Jamaica', 'YYYY-MM-DD HH24:MI') at,
             o.status,
             to_char(o.synced_at at time zone 'America/Jamaica', 'YYYY-MM-DD HH24:MI') status_at,
             (select json_agg(json_build_object('desc', i.line_description, 'owed', i.open_qty) order by i.line_description)
                from so_ordered_items i where i.order_nbr = a.nbr and i.order_type = 'SO' and i.open_qty > 0) items
      from ss_backorder_acu a join sales_orders o on o.order_nbr = a.nbr and o.order_type = 'SO'
      where a.env = 'live' and a.state = 'done' and a.at > now() - interval '14 days' and o.customer in (select customer_id from mine)) d), '[]'::json),
    'orders', coalesce((select json_agg(o order by o.date, o.nbr) from (
      select it.order_nbr nbr, it.customer c, (select customer_name from customers cu where cu.customer_id = it.customer) name, to_char(it.order_date, 'YYYY-MM-DD') date,
             round(sum(it.open_qty * it.unit_price)) val,
             (select t.v from ss_hub_ticks t where t.k = 'bod_' || regexp_replace(it.order_nbr, '[^A-Za-z0-9_-]', '_', 'g') and t.v in ('close','re')) v,
             (select t.by_name from ss_hub_ticks t where t.k = 'bod_' || regexp_replace(it.order_nbr, '[^A-Za-z0-9_-]', '_', 'g') and t.v in ('close','re')) by_name,
             (select to_char(t.at at time zone 'America/Jamaica', 'YYYY-MM-DD HH24:MI') from ss_hub_ticks t where t.k = 'bod_' || regexp_replace(it.order_nbr, '[^A-Za-z0-9_-]', '_', 'g') and t.v in ('close','re')) at,
             (select json_build_object('state', a.state, 'env', a.env, 'decision', a.decision, 'message', a.message, 'status_after', a.status_after)
                from ss_backorder_acu a where a.nbr = it.order_nbr) acu,
             json_agg(json_build_object('sku', it.inventory_id, 'desc', it.line_description, 'owed', it.open_qty, 'onhand', it.qty_on_hand, 'demand', it.demand,
                      'newer', it.newer, 'invd', to_char(it.invd, 'YYYY-MM-DD')) order by it.line_description) items
      from it group by it.order_nbr, it.customer, it.order_date) o), '[]'::json)) into v_out;
  return v_out;
end $function$;
