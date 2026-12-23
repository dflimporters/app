-- DFL Sales Centre: GP and returns. A SECOND read-only function so the working sales_hub_data stays untouched.
-- Same gate as sales_hub_data (is_price_approver() = Scott only). Writes nothing, changes no tables.
--
-- Numbers follow the data rules in CLAUDE.md, straight from invoiced_items:
--   tran_type in INV/CRM/DRM, not Voided/Rejected, not the two USD accounts; revenue = ext_amount, GP = ext_profit.
--   Credits are already negative. Reps are normalised (Kimberly Brown -> Oniel Carby; Shallet Marsh. / SHALLET ROUTE SALES -> Shallet Marsh).
-- Credit memo lines with no inventory_id (bad goods and price adjustments) are NOT product returns. They are shown as their own
-- line ("No product") so the totals tie to the invoice records. The Category Manager hub's cmd_* tables leave them out,
-- which is why its company GP runs about 1.2 points higher.
-- Detail lists reuse the Category Manager hub's own tables: cmd_slip (lines under 20% GP, last ~60 days), cmd_ret_line / cmd_ret_info
-- (credit memos and return reasons since 19 Aug), cmd_give (giveaways).
--
-- Parts: margin, returns, gp_customer, gp_rep, gp_product, gp_order.

create or replace function public.sales_hub_money(p_part text, p jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $fn$
declare
  v_out   jsonb;
  v_today date := (now() at time zone 'America/Jamaica')::date;
  v_y0    date := date_trunc('year',  (now() at time zone 'America/Jamaica'))::date;
  v_ms    date := date_trunc('month', (now() at time zone 'America/Jamaica'))::date;
  v_ly0   date := (date_trunc('year', (now() at time zone 'America/Jamaica')) - interval '1 year')::date;
  v_lyd   date := ((now() at time zone 'America/Jamaica')::date - interval '1 year')::date;
  v_floor numeric;
  v_id    text;
begin
  if not public.is_price_approver() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  p := coalesce(p, '{}'::jsonb);
  v_floor := coalesce(nullif(p->>'floor', '')::numeric, 0.20);

  -- ───────────────────────── margin ─────────────────────────
  if p_part = 'margin' then
    with base as materialized (
      select (i.invoice_date >= v_y0) as ty,
             (i.invoice_date >= v_y0 or i.invoice_date < v_lyd + 1) as cmp,
             date_trunc('month', i.invoice_date)::date as m,
             coalesce(nullif(i.item_class, ''), 'No product') as cat,
             case when i.salesperson = 'Kimberly Brown' then 'Oniel Carby'
                  when i.salesperson in ('Shallet Marsh.', 'SHALLET ROUTE SALES') then 'Shallet Marsh'
                  else coalesce(nullif(i.salesperson, ''), 'Unassigned') end as rep,
             i.customer_id as cid, i.customer_name as cn, i.tran_type as tt,
             (coalesce(i.inventory_id, '') = '') as np,
             i.ext_amount as rev, i.ext_profit as gp
      from public.invoiced_items i
      where i.invoice_date >= v_ly0 and i.invoice_date < v_today + 1
        and i.tran_type in ('INV', 'CRM', 'DRM')
        and (i.invoice_status not in ('Voided', 'Rejected') or i.invoice_status is null)
        and i.customer_id not in ('C000007259', 'C000009702')
    ),
    tot as (
      select sum(rev) filter (where ty) ty_rev, sum(gp) filter (where ty) ty_gp,
             sum(rev) filter (where not ty and cmp) ly_rev, sum(gp) filter (where not ty and cmp) ly_gp,
             sum(rev) filter (where ty and m = v_ms) mtd_rev, sum(gp) filter (where ty and m = v_ms) mtd_gp,
             sum(rev) filter (where not ty and cmp and m = (v_ms - interval '1 year')::date) lmtd_rev,
             sum(gp)  filter (where not ty and cmp and m = (v_ms - interval '1 year')::date) lmtd_gp,
             sum(rev) filter (where ty and np) ty_np_rev, sum(rev) filter (where not ty and cmp and np) ly_np_rev,
             -sum(gp) filter (where ty and tt <> 'CRM' and rev > 0 and gp < 0) ty_below_loss,
             count(*) filter (where ty and tt <> 'CRM' and rev > 0 and gp < 0) ty_below_n
      from base
    ),
    mm as (
      select extract(month from m)::int mo, ty, sum(rev) rev, sum(gp) gp, sum(rev) filter (where np) np_rev from base group by 1, 2
    ),
    mon as (
      select g.mo, a.rev, a.gp, a.np_rev, l.rev l_rev, l.gp l_gp
      from generate_series(1, 12) g(mo)
      left join mm a on a.mo = g.mo and a.ty
      left join mm l on l.mo = g.mo and not l.ty
    ),
    cats as (
      select cat, sum(rev) filter (where ty) rev, sum(gp) filter (where ty) gp,
             sum(rev) filter (where not ty and cmp) lrev, sum(gp) filter (where not ty and cmp) lgp,
             -sum(gp) filter (where ty and tt <> 'CRM' and rev > 0 and gp < 0) loss
      from base group by cat
    ),
    reps as (
      select rep, sum(rev) filter (where ty) rev, sum(gp) filter (where ty) gp,
             sum(rev) filter (where not ty and cmp) lrev, sum(gp) filter (where not ty and cmp) lgp,
             sum(rev) filter (where ty and m = v_ms) mrev, sum(gp) filter (where ty and m = v_ms) mgp
      from base group by rep
    ),
    custs as (
      select cid, max(cn) cn, sum(rev) filter (where ty) rev, sum(gp) filter (where ty) gp,
             sum(rev) filter (where not ty and cmp) lrev, sum(gp) filter (where not ty and cmp) lgp
      from base group by cid
    ),
    falling as (
      select cid, cn, rev, gp, lrev, lgp,
             gp / nullif(rev, 0) - lgp / nullif(lrev, 0) as d, (gp / nullif(rev, 0) - lgp / nullif(lrev, 0)) * rev as imp
      from custs where rev >= 500000 and lrev >= 500000 and gp / nullif(rev, 0) - lgp / nullif(lrev, 0) <= -0.03
      order by 8 limit 40
    )
    select jsonb_build_object(
      'as_at', v_today, 'floor', v_floor,
      'co', (select jsonb_build_object(
               'rev', round(ty_rev), 'gp', round(ty_gp), 'lrev', round(ly_rev), 'lgp', round(ly_gp),
               'mrev', round(mtd_rev), 'mgp', round(mtd_gp), 'lmrev', round(lmtd_rev), 'lmgp', round(lmtd_gp),
               'np_rev', round(ty_np_rev), 'lnp_rev', round(ly_np_rev),
               'below_loss', round(ty_below_loss), 'below_n', ty_below_n) from tot),
      'months', (select coalesce(jsonb_agg(jsonb_build_object('mo', mo, 'rev', round(rev), 'gp', round(gp), 'np_rev', round(np_rev),
                   'lrev', round(l_rev), 'lgp', round(l_gp)) order by mo), '[]'::jsonb) from mon),
      'cats', (select coalesce(jsonb_agg(jsonb_build_object('c', cat, 'rev', round(rev), 'gp', round(gp), 'lrev', round(lrev), 'lgp', round(lgp),
                   'loss', round(coalesce(loss, 0))) order by rev desc nulls last), '[]'::jsonb) from cats where coalesce(rev, 0) <> 0 or coalesce(lrev, 0) <> 0),
      'reps', (select coalesce(jsonb_agg(jsonb_build_object('rep', rep, 'rev', round(rev), 'gp', round(gp), 'lrev', round(lrev), 'lgp', round(lgp),
                   'mrev', round(mrev), 'mgp', round(mgp)) order by rev desc nulls last), '[]'::jsonb) from reps where coalesce(rev, 0) >= 500000),
      'falling', (select coalesce(jsonb_agg(jsonb_build_object('id', cid, 'name', cn, 'rev', round(rev), 'gp', round(gp), 'lrev', round(lrev), 'lgp', round(lgp),
                   'imp', round(imp)) order by imp), '[]'::jsonb) from falling)
    ) into v_out;

    -- lines that went out under 20% GP (the Category Manager hub's own list, last ~60 days)
    select v_out || jsonb_build_object(
      'slip', jsonb_build_object(
        'below_n', count(*) filter (where s.gp < 0),
        'below_loss', round(coalesce(-sum(s.gp) filter (where s.gp < 0), 0)),
        'low_n', count(*) filter (where s.gp >= 0),
        'from', min(s.dt),
        'below', coalesce((select jsonb_agg(to_jsonb(x)) from (
                   select s2.ref, s2.dt, s2.cid, s2.cn, s2.c, s2.sku, s2.d, round(s2.qty, 1) qty, round(s2.price, 2) price, round(s2.cost, 2) cost,
                          round(s2.rev) rev, round(s2.gp) gp, s2.rep, s2.area
                   from public.cmd_slip s2 where s2.gp < 0 order by s2.gp limit 60) x), '[]'::jsonb),
        'low', coalesce((select jsonb_agg(to_jsonb(x)) from (
                   select s2.ref, s2.dt, s2.cid, s2.cn, s2.c, s2.sku, s2.d, round(s2.qty, 1) qty, round(s2.price, 2) price, round(s2.cost, 2) cost,
                          round(s2.rev) rev, round(s2.gp) gp, s2.rep, s2.area
                   from public.cmd_slip s2 where s2.gp >= 0 order by (s2.rev * 0.20 - s2.gp) desc limit 60) x), '[]'::jsonb)))
      into v_out
    from public.cmd_slip s;

    -- open orders priced under the floor (free goods at J$0 are left out)
    select v_out || jsonb_build_object('risk', coalesce(jsonb_agg(to_jsonb(r) order by r.score desc), '[]'::jsonb),
                                        'risk_n', count(*), 'risk_loss', round(coalesce(sum(r.loss), 0)), 'risk_short', round(coalesce(sum(r.short), 0)))
      into v_out
    from (
      select o.order_nbr nbr, max(o.order_status) st, max(o.customer_id) cid, max(o.customer_name) cust, max(o.salesperson) rep, max(o.sales_area) area,
             (v_today - min(o.order_date)) days, count(*) n_lines, round(sum(o.unit_price * o.open_qty)) val,
             round(sum(greatest(o.unit_cost - o.unit_price, 0) * o.open_qty)) loss,
             round(sum(greatest(o.unit_price * v_floor - (o.unit_price - o.unit_cost), 0) * o.open_qty)) short,
             round(sum(greatest(o.unit_cost - o.unit_price, 0) * o.open_qty) * 3 + sum(greatest(o.unit_price * v_floor - (o.unit_price - o.unit_cost), 0) * o.open_qty)) score,
             (select jsonb_build_object('sku', w.inventory_id, 'd', w.line_description, 'price', w.unit_price, 'cost', w.unit_cost,
                                        'gpp', round((w.unit_price - w.unit_cost) / w.unit_price, 4))
              from public.so_ordered_items w
              where w.order_nbr = o.order_nbr and w.open_qty > 0 and w.unit_price > 0 and w.unit_cost > 0
              order by (w.unit_price - w.unit_cost) / w.unit_price limit 1) worst
      from public.so_ordered_items o
      where o.order_type = 'SO' and o.open_qty > 0
        and o.order_status in ('Open', 'Back Order', 'Shipping', 'On Hold', 'Credit Hold')
        and o.unit_price > 0 and o.unit_cost > 0 and (o.unit_price - o.unit_cost) / nullif(o.unit_price, 0) < v_floor
      group by o.order_nbr
      having sum(greatest(o.unit_cost - o.unit_price, 0) * o.open_qty) * 3 + sum(greatest(o.unit_price * v_floor - (o.unit_price - o.unit_cost), 0) * o.open_qty) >= 25000
      order by 12 desc limit 40
    ) r;

    -- giveaways (promotions, appreciation, samples, donations)
    select v_out || jsonb_build_object('give', coalesce(jsonb_agg(jsonb_build_object('typ', typ, 'ytd', round(ytd), 'lytd', round(lytd),
             'gp', round(gp), 'lgp', round(lgp), 'n', n) order by ytd desc), '[]'::jsonb))
      into v_out
    from (select typ, sum(ytd) ytd, sum(lytd) lytd, sum(gp_ytd) gp, sum(gp_lytd) lgp, sum(inv_ytd) n
          from public.cmd_give where typ <> '*' group by typ) g;
    return v_out;
  end if;

  -- ───────────────────────── returns and credits ─────────────────────────
  if p_part = 'returns' then
    with base as materialized (
      select (i.invoice_date >= v_y0) as ty,
             (i.invoice_date >= v_y0 or i.invoice_date < v_lyd + 1) as cmp,
             date_trunc('month', i.invoice_date)::date as m, i.invoice_date::date as dt,
             coalesce(nullif(i.item_class, ''), 'No product') as cat,
             case when i.salesperson = 'Kimberly Brown' then 'Oniel Carby'
                  when i.salesperson in ('Shallet Marsh.', 'SHALLET ROUTE SALES') then 'Shallet Marsh'
                  else coalesce(nullif(i.salesperson, ''), 'Unassigned') end as rep,
             i.customer_id as cid, i.customer_name as cn, i.tran_type as tt,
             (coalesce(i.inventory_id, '') = '') as np, i.ext_amount as rev
      from public.invoiced_items i
      where i.invoice_date >= v_ly0 and i.invoice_date < v_today + 1
        and i.tran_type in ('INV', 'CRM', 'DRM')
        and (i.invoice_status not in ('Voided', 'Rejected') or i.invoice_status is null)
        and i.customer_id not in ('C000007259', 'C000009702')
    ),
    tot as (
      select -sum(rev) filter (where ty and tt = 'CRM' and not np) cr, -sum(rev) filter (where not ty and cmp and tt = 'CRM' and not np) lcr,
             -sum(rev) filter (where ty and tt = 'CRM' and np) np, -sum(rev) filter (where not ty and cmp and tt = 'CRM' and np) lnp,
             sum(rev) filter (where ty and tt <> 'CRM') gross, sum(rev) filter (where not ty and cmp and tt <> 'CRM') lgross,
             -sum(rev) filter (where ty and tt = 'CRM' and not np and m = v_ms) mcr, sum(rev) filter (where ty and tt <> 'CRM' and m = v_ms) mgross
      from base
    ),
    mm as (
      select extract(month from m)::int mo, ty,
             -sum(rev) filter (where tt = 'CRM' and not np) cr, -sum(rev) filter (where tt = 'CRM' and np) np,
             sum(rev) filter (where tt <> 'CRM') gross
      from base group by 1, 2
    ),
    mon as (
      select g.mo, a.cr, a.np, a.gross, l.cr lcr, l.gross lgross
      from generate_series(1, 12) g(mo)
      left join mm a on a.mo = g.mo and a.ty
      left join mm l on l.mo = g.mo and not l.ty
    ),
    cats as (
      select cat, -sum(rev) filter (where ty and tt = 'CRM') cr, -sum(rev) filter (where not ty and cmp and tt = 'CRM') lcr,
             sum(rev) filter (where ty and tt <> 'CRM') gross
      from base where not np group by cat
    ),
    custs as (
      select cid, max(cn) cn, -sum(rev) filter (where ty and tt = 'CRM') cr, -sum(rev) filter (where not ty and cmp and tt = 'CRM') lcr,
             sum(rev) filter (where ty and tt <> 'CRM') gross
      from base where not np group by cid
    ),
    reps as (
      select rep, -sum(rev) filter (where ty and tt = 'CRM') cr, -sum(rev) filter (where not ty and cmp and tt = 'CRM') lcr,
             sum(rev) filter (where ty and tt <> 'CRM') gross
      from base where not np group by rep
    ),
    npc as (
      select cid, max(cn) cn, -sum(rev) amt, count(*) n from base
      where np and tt = 'CRM' and dt >= v_today - 90 group by cid order by 3 desc limit 15
    )
    select jsonb_build_object(
      'as_at', v_today,
      'co', (select jsonb_build_object('cr', round(cr), 'lcr', round(lcr), 'np', round(np), 'lnp', round(lnp), 'gross', round(gross), 'lgross', round(lgross),
                                       'mcr', round(mcr), 'mgross', round(mgross)) from tot),
      'months', (select jsonb_agg(jsonb_build_object('mo', mo, 'cr', round(cr), 'np', round(np), 'gross', round(gross), 'lcr', round(lcr), 'lgross', round(lgross)) order by mo) from mon),
      'cats', (select coalesce(jsonb_agg(jsonb_build_object('c', cat, 'cr', round(cr), 'lcr', round(lcr), 'gross', round(gross)) order by cr desc nulls last), '[]'::jsonb)
               from cats where coalesce(cr, 0) > 0),
      'custs', (select coalesce(jsonb_agg(jsonb_build_object('id', cid, 'name', cn, 'cr', round(cr), 'lcr', round(lcr), 'gross', round(gross)) order by cr desc), '[]'::jsonb)
                from (select * from custs where coalesce(cr, 0) > 0 order by cr desc limit 40) z),
      'reps', (select coalesce(jsonb_agg(jsonb_build_object('rep', rep, 'cr', round(cr), 'lcr', round(lcr), 'gross', round(gross)) order by cr desc), '[]'::jsonb)
               from reps where coalesce(cr, 0) > 0 and coalesce(gross, 0) >= 500000),
      'np_recent', (select coalesce(jsonb_agg(jsonb_build_object('id', cid, 'name', cn, 'amt', round(amt), 'n', n) order by amt desc), '[]'::jsonb) from npc)
    ) into v_out;

    -- why they came back (credit memos since 19 Aug, the Category Manager hub's own list)
    select v_out || jsonb_build_object(
      'from', (select min(dt) from public.cmd_ret_line),
      'reasons', coalesce((select jsonb_agg(to_jsonb(x) order by x.amt desc) from (
                   select coalesce(i.rc_code, 'No reason recorded') code, count(distinct l.ref) n, round(sum(l.amt)) amt
                   from public.cmd_ret_line l
                   left join public.cmd_ret_info i on i.ref = l.ref and i.sku = coalesce(l.sku, '')
                   group by 1) x), '[]'::jsonb),
      'big', coalesce((select jsonb_agg(to_jsonb(x) order by x.amt desc) from (
                   select l.ref, min(l.dt) dt, min(l.cid) cid, min(l.cn) cn, round(sum(l.amt)) amt, min(l.rep) rep, min(l.area) area,
                          count(*) n, max(coalesce(i.rc_code, '')) code, min(i.inv_date) inv_date
                   from public.cmd_ret_line l
                   left join public.cmd_ret_info i on i.ref = l.ref and i.sku = coalesce(l.sku, '')
                   group by l.ref having sum(l.amt) >= 100000
                   order by sum(l.amt) desc limit 30) x), '[]'::jsonb)) into v_out;
    return v_out;
  end if;

  -- ───────────────────────── pop-up GP: customer ─────────────────────────
  if p_part = 'gp_customer' then
    v_id := p->>'id';
    with b as materialized (
      select (i.invoice_date >= v_y0) ty, (i.invoice_date >= v_y0 or i.invoice_date < v_lyd + 1) cmp,
             date_trunc('month', i.invoice_date)::date m, i.invoice_date::date dt, coalesce(nullif(i.item_class, ''), 'No product') cat,
             i.tran_type tt, i.ext_amount rev, i.ext_profit gp, i.reference_number ref, i.inventory_id sku, i.description d,
             i.quantity qty, i.unit_price price, i.unit_cost cost
      from public.invoiced_items i
      where i.customer_id = v_id and i.invoice_date >= v_ly0 and i.invoice_date < v_today + 1
        and i.tran_type in ('INV', 'CRM', 'DRM') and (i.invoice_status not in ('Voided', 'Rejected') or i.invoice_status is null)
    )
    select jsonb_build_object(
      'rev', round(coalesce(sum(rev) filter (where ty), 0)), 'gp', round(coalesce(sum(gp) filter (where ty), 0)),
      'lrev', round(coalesce(sum(rev) filter (where not ty and cmp), 0)), 'lgp', round(coalesce(sum(gp) filter (where not ty and cmp), 0)),
      'mrev', round(coalesce(sum(rev) filter (where ty and m = v_ms), 0)), 'mgp', round(coalesce(sum(gp) filter (where ty and m = v_ms), 0)),
      'cr', round(coalesce(-sum(rev) filter (where ty and tt = 'CRM'), 0)), 'lcr', round(coalesce(-sum(rev) filter (where not ty and cmp and tt = 'CRM'), 0)),
      'gross', round(coalesce(sum(rev) filter (where ty and tt <> 'CRM'), 0)),
      'cats', coalesce((select jsonb_agg(to_jsonb(x) order by x.rev desc) from (
                select cat c, round(sum(rev)) rev, round(sum(gp)) gp from b where ty group by cat having sum(rev) > 0 order by sum(rev) desc limit 6) x), '[]'::jsonb),
      'low', coalesce((select jsonb_agg(to_jsonb(x)) from (
                select ref, dt, sku, d, round(qty, 1) qty, round(price, 2) price, round(cost, 2) cost, round(rev) rev, round(gp) gp
                from b where tt = 'INV' and rev > 0 and price > 0 and gp / nullif(rev, 0) < v_floor and dt >= v_today - 90
                order by (rev * v_floor - gp) desc limit 5) x), '[]'::jsonb),
      'low_n', count(*) filter (where tt = 'INV' and rev > 0 and price > 0 and gp / nullif(rev, 0) < v_floor and dt >= v_today - 90)
    ) into v_out from b;
    return v_out;
  end if;

  -- ───────────────────────── pop-up GP: rep ─────────────────────────
  if p_part = 'gp_rep' then
    v_id := p->>'rep';
    with b as materialized (
      select (i.invoice_date >= v_y0) ty, (i.invoice_date >= v_y0 or i.invoice_date < v_lyd + 1) cmp,
             date_trunc('month', i.invoice_date)::date m, i.invoice_date::date dt, i.customer_id cid, i.customer_name cn,
             i.tran_type tt, i.ext_amount rev, i.ext_profit gp, i.unit_price price
      from public.invoiced_items i
      where (case when i.salesperson = 'Kimberly Brown' then 'Oniel Carby'
                  when i.salesperson in ('Shallet Marsh.', 'SHALLET ROUTE SALES') then 'Shallet Marsh' else i.salesperson end) = v_id
        and i.invoice_date >= v_ly0 and i.invoice_date < v_today + 1
        and i.tran_type in ('INV', 'CRM', 'DRM') and (i.invoice_status not in ('Voided', 'Rejected') or i.invoice_status is null)
        and i.customer_id not in ('C000007259', 'C000009702')
    )
    select jsonb_build_object(
      'rev', round(coalesce(sum(rev) filter (where ty), 0)), 'gp', round(coalesce(sum(gp) filter (where ty), 0)),
      'lrev', round(coalesce(sum(rev) filter (where not ty and cmp), 0)), 'lgp', round(coalesce(sum(gp) filter (where not ty and cmp), 0)),
      'mrev', round(coalesce(sum(rev) filter (where ty and m = v_ms), 0)), 'mgp', round(coalesce(sum(gp) filter (where ty and m = v_ms), 0)),
      'cr', round(coalesce(-sum(rev) filter (where ty and tt = 'CRM'), 0)), 'lcr', round(coalesce(-sum(rev) filter (where not ty and cmp and tt = 'CRM'), 0)),
      'gross', round(coalesce(sum(rev) filter (where ty and tt <> 'CRM'), 0)),
      'low_n', count(*) filter (where tt = 'INV' and rev > 0 and price > 0 and gp / nullif(rev, 0) < v_floor and dt >= v_today - 90),
      'low_loss', round(coalesce(sum(rev * v_floor - gp) filter (where tt = 'INV' and rev > 0 and price > 0 and gp / nullif(rev, 0) < v_floor and dt >= v_today - 90), 0)),
      'weak', coalesce((select jsonb_agg(to_jsonb(x) order by x.gpp) from (
                select cid id, max(cn) name, round(sum(rev)) rev, round(sum(gp)) gp, round(sum(gp) / nullif(sum(rev), 0), 4) gpp
                from b where ty group by cid having sum(rev) >= 300000 order by sum(gp) / nullif(sum(rev), 0) limit 5) x), '[]'::jsonb)
    ) into v_out from b;
    return v_out;
  end if;

  -- ───────────────────────── pop-up GP: product ─────────────────────────
  if p_part = 'gp_product' then
    v_id := p->>'sku';
    select jsonb_build_object(
      'rev', round(coalesce(s.ytd_rev, 0)), 'gp', round(coalesce(s.ytd_gp, 0)), 'lrev', round(coalesce(s.ly_rev, 0)), 'lgp', round(coalesce(s.ly_gp, 0)),
      'list', s.list_price, 'cost', round(s.avg_cost, 2), 'ret', round(coalesce(-s.ret_ytd, 0)), 'ret_qty', s.ret_ytd_qty, 'oos_days', s.oos_days,
      'gp_at_list', case when s.list_price > 0 and s.avg_cost > 0 then round((s.list_price - s.avg_cost) / s.list_price, 4) end)
      into v_out from public.cmd_sku s where s.sku = v_id;
    v_out := coalesce(v_out, '{}'::jsonb) || (
      select jsonb_build_object(
        'q_qty', round(coalesce(sum(i.quantity), 0), 1),
        'q_avg_price', round(sum(i.ext_amount) / nullif(sum(i.quantity), 0), 2),
        'q_avg_cost', round(sum(i.ext_cost) / nullif(sum(i.quantity), 0), 2),
        'q_low_price', round(min(i.unit_price) filter (where i.unit_price > 0), 2),
        'q_low_n', count(*) filter (where i.ext_amount > 0 and i.unit_price > 0 and i.ext_profit / nullif(i.ext_amount, 0) < v_floor))
      from public.invoiced_items i
      where i.inventory_id = v_id and i.tran_type = 'INV' and i.invoice_date >= v_today - 90
        and (i.invoice_status not in ('Voided', 'Rejected') or i.invoice_status is null) and i.customer_id not in ('C000007259', 'C000009702'));
    return v_out;
  end if;

  -- ───────────────────────── pop-up GP: order ─────────────────────────
  if p_part = 'gp_order' then
    v_id := p->>'nbr';
    select jsonb_build_object(
      'lines', coalesce(jsonb_agg(jsonb_build_object('sku', o.inventory_id, 'd', o.line_description, 'qty', o.open_qty, 'price', o.unit_price, 'cost', o.unit_cost,
                 'gpp', case when o.unit_price > 0 then round((o.unit_price - o.unit_cost) / o.unit_price, 4) end) order by o.line_nbr), '[]'::jsonb),
      'val', round(coalesce(sum(o.unit_price * o.open_qty), 0)),
      'gp', round(coalesce(sum((o.unit_price - o.unit_cost) * o.open_qty) filter (where o.unit_price > 0 and o.unit_cost > 0), 0)),
      'gval', round(coalesce(sum(o.unit_price * o.open_qty) filter (where o.unit_price > 0 and o.unit_cost > 0), 0)))
      into v_out
    from public.so_ordered_items o where o.order_nbr = v_id and o.order_type = 'SO' and o.open_qty > 0;
    return v_out;
  end if;

  raise exception 'unknown part %', p_part;
end
$fn$;

revoke all on function public.sales_hub_money(text, jsonb) from public, anon;
grant execute on function public.sales_hub_money(text, jsonb) to authenticated;
