-- Short shipments: add where the stock is now (71, Ashenheim, Bell Road, others) to the short items.
-- Read-only. Re-runnable. Replaces short_ship_data() from 2026-12-23_short_shipments.sql.

-- Available stock by warehouse for one item, 71 first. [] = none anywhere; null = no stock feed, so not known.
create or replace function public.short_ship_stock(p_sku text)
returns jsonb language sql stable set search_path to 'public'
as $$
  select case when not exists (select 1 from public.stock_by_warehouse) then null else
    coalesce((select jsonb_agg(jsonb_build_object('wh', warehouse_id, 'name', warehouse_name, 'qty', available)
                order by case warehouse_id when '71' then 1 when 'ASHENHIEM' then 2 when 'BELL' then 3 else 4 end, available desc)
                from public.stock_by_warehouse where inventory_id = p_sku and available > 0), '[]'::jsonb) end
$$;
revoke all on function public.short_ship_stock(text) from public, anon, authenticated;

create or replace function public.short_ship_data(p_part text, p jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security definer set search_path to 'public', 'pg_temp'
as $$
declare
  v_today date := (now() at time zone 'America/Jamaica')::date;
  v_days  int  := least(greatest(coalesce((p->>'days')::int, 7), 1), 92);
  v_from  date;
  v_out   jsonb;
begin
  if not public.can_view_short_shipments() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  v_from := v_today - (v_days - 1);

  if p_part = 'floor' then
    -- Loads not yet confirmed: the checker's count wins over the picker's. Only lines somebody has recorded.
    with l as (
      select id, load_nbr, load_date, check_status from public.loads
       where env = 'live' and load_date >= v_today - 3 and closed_at is null and released_at is null
         and coalesce(check_status, '') not in ('confirmed', 'partial')
    ), need as (
      select l.id load_id, sl.inventory_id, max(sl.description) description, max(sl.uom) uom,
             sum(sl.shipped_qty) need, max(sl.unit_price) price,
             jsonb_agg(jsonb_build_object('name', s.customer_name, 'qty', sl.shipped_qty, 'seg', c.segment,
                        'order', sl.order_nbr, 'key', coalesce(c.segment in ('Key','Chain'), false))
                       order by coalesce(c.segment in ('Key','Chain'), false) desc, s.customer_name) custs,
             bool_or(coalesce(c.segment in ('Key','Chain'), false)) is_key
        from l
        join public.load_shipments ls on ls.load_id = l.id
        join public.shipment_lines sl on sl.env = 'live' and sl.shipment_nbr = ls.shipment_nbr and sl.shipped_qty > 0
        left join public.shipments s on s.shipment_nbr = ls.shipment_nbr
        left join public.customers c on c.customer_id = s.customer_id
       where not exists (select 1 from public.load_gone_shipments g where g.load_id = l.id and g.shipment_nbr = ls.shipment_nbr)
       group by l.id, sl.inventory_id
    ), short as (
      select n.*, l.load_nbr, l.load_date, coalesce(ci.checked_qty, pl.picked_qty) got,
             case when ci.checked_qty is not null then 'checked' else 'picked' end stage
        from need n
        join l on l.id = n.load_id
        left join public.pick_lines pl on pl.load_id = n.load_id and pl.inventory_id = n.inventory_id
        left join public.check_items ci on ci.load_id = n.load_id and ci.inventory_id = n.inventory_id
       where coalesce(ci.checked_qty, pl.picked_qty) < n.need
    )
    select coalesce(jsonb_agg(jsonb_build_object('load', load_nbr, 'date', load_date, 'sku', inventory_id,
             'item', description, 'uom', uom, 'need', need, 'got', got, 'stage', stage, 'key', is_key,
             'value', round((need - got) * coalesce(price, 0)), 'customers', custs,
             'stock', public.short_ship_stock(inventory_id), 'stock_at', (select max(synced_at) from public.stock_by_warehouse))
             order by is_key desc, (need - got) * coalesce(price, 0) desc), '[]'::jsonb)
      into v_out from short;
    return v_out;
  end if;

  if p_part not in ('summary', 'lines') then
    raise exception 'unknown part %', p_part;
  end if;

  -- Confirmed loads: every line that left short.
  with x as (
    select ck.shipment_nbr, ck.line_nbr, ck.inventory_id, l.load_nbr, l.load_date,
           sl.description, sl.uom, sl.order_type, sl.order_nbr, sl.order_line_nbr,
           ck.shipped_qty planned, ck.final_qty went, ck.note,
           (ck.shipped_qty - ck.final_qty) * coalesce(sl.unit_price, 0) value,
           ck.shipped_qty * coalesce(sl.unit_price, 0) planned_value,
           coalesce(s.customer_name, so.customer_name, 'Unknown customer') customer,
           c.segment, coalesce(c.segment in ('Key','Chain'), false) is_key
      from public.check_lines ck
      join public.loads l on l.id = ck.load_id and l.env = 'live' and l.check_status in ('confirmed', 'partial')
      left join public.shipment_lines sl on sl.env = 'live' and sl.shipment_nbr = ck.shipment_nbr
                                         and sl.line_nbr = ck.line_nbr and sl.inventory_id = ck.inventory_id
      left join public.shipments s on s.shipment_nbr = ck.shipment_nbr
      left join public.sales_orders so on so.order_nbr = sl.order_nbr and so.order_type = sl.order_type
      left join public.customers c on c.customer_id = coalesce(s.customer_id, so.customer)
     where l.load_date >= v_from
  )
  select case when p_part = 'lines' then
    (select coalesce(jsonb_agg(jsonb_build_object('sku', x.inventory_id, 'item', x.description, 'uom', x.uom,
              'planned', x.planned, 'went', x.went, 'value', round(x.value), 'note', x.note,
              'order', x.order_nbr, 'open', i.open_qty,
              'stock', public.short_ship_stock(x.inventory_id)) order by x.value desc), '[]'::jsonb)
       from x
       left join public.so_ordered_items i on i.order_type = x.order_type and i.order_nbr = x.order_nbr
                                          and i.line_nbr = x.order_line_nbr
      where x.shipment_nbr = p->>'shipment' and x.went < x.planned)
  else jsonb_build_object(
    'from', v_from, 'to', v_today, 'stock_at', (select max(synced_at) from public.stock_by_warehouse),
    'totals', (select jsonb_agg(t) from (
        select is_key, count(distinct shipment_nbr) shipments,
               count(distinct shipment_nbr) filter (where went < planned) short_shipments,
               round(coalesce(sum(value) filter (where went < planned), 0)) short_value,
               round(coalesce(sum(planned_value), 0)) planned_value
          from x group by is_key) t),
    'shipments', (select coalesce(jsonb_agg(t order by t.is_key desc, t.value desc), '[]'::jsonb) from (
        select shipment_nbr shipment, max(load_date) date, max(load_nbr) load, max(order_nbr) "order",
               max(customer) customer, max(segment) segment, bool_or(is_key) is_key,
               count(*) lines, count(*) filter (where went < planned) short_lines,
               round(coalesce(sum(value) filter (where went < planned), 0)) value,
               round(sum(planned_value)) planned_value
          from x group by shipment_nbr
        having count(*) filter (where went < planned) > 0) t
        where t.is_key or coalesce((p->>'all')::boolean, false)),
    'items', (select coalesce(jsonb_agg(to_jsonb(t) || jsonb_build_object('stock', public.short_ship_stock(t.sku)) order by t.times desc, t.value desc), '[]'::jsonb) from (
        select inventory_id sku, max(description) item, count(*) times,
               count(*) filter (where is_key) key_times, round(sum(value)) value
          from x where went < planned group by inventory_id order by count(*) desc, sum(value) desc limit 25) t)
  ) end into v_out;
  return v_out;
end $$;

