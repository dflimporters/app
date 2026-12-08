-- Category Manager Dashboard: who may read it. For now only the price approver (Scott), the same person
-- the Category Budget page and price approvals are limited to. To open it to category managers later,
-- change can_view_cmd() below (one place); the table policies and cmd_open_orders() follow it.
-- Applied to the live project on 2026-12-08 (supersedes the anon_read_* policies in 20261207000000).

create or replace function can_view_cmd() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(is_price_approver(), false);
$$;
revoke all on function can_view_cmd() from public, anon, authenticated;
grant execute on function can_view_cmd() to authenticated;

do $$
declare t text;
begin
  foreach t in array array['cmd_meta','cmd_cm','cmd_month','cmd_dim_month','cmd_week','cmd_cust','cmd_sku','cmd_sku_month','cmd_slip','cmd_ret_line','cmd_budget','cmd_mtd'] loop
    execute format('drop policy if exists %I on %I', 'anon_read_'||t, t);
    execute format('drop policy if exists %I on %I', 'cmd_viewer_read', t);
    execute format('create policy cmd_viewer_read on %I for select to authenticated using (can_view_cmd())', t);
    execute format('revoke all on %I from anon', t);
  end loop;
end $$;

-- Open sales-order lines, live. so_ordered_items has no client grant for anon or authenticated, so the page
-- reads it through this function, which checks the caller and returns only the columns the page uses.
create or replace function cmd_open_orders() returns table (
  order_nbr text, line_nbr integer, order_type text, order_date date, order_status text, customer_id text, customer_name text,
  inventory_id text, line_description text, item_class text, open_qty numeric, qty_on_hand numeric, unit_price numeric,
  unit_cost numeric, salesperson text, sales_area text, latency_days integer)
language plpgsql stable security definer set search_path = public as $$
begin
  if not can_view_cmd() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return query
  select o.order_nbr, o.line_nbr, o.order_type, o.order_date, o.order_status, o.customer_id, o.customer_name,
         o.inventory_id, o.line_description, o.item_class, o.open_qty, o.qty_on_hand, o.unit_price,
         o.unit_cost, o.salesperson, o.sales_area, o.latency_days
  from so_ordered_items o
  where o.order_type = 'SO' and o.open_qty > 0
    and o.order_status in ('Open','Back Order','Shipping','On Hold','Credit Hold')
  order by o.order_nbr, o.line_nbr;
end $$;
revoke all on function cmd_open_orders() from public, anon, authenticated;
grant execute on function cmd_open_orders() to authenticated;
