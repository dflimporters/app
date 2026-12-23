-- ELEVENTH manual edit to budget_2026, 2026-12-14, approved by Scott Chambers (already applied as migration budget_dec_move_dionne_to_ruth_ann).
-- December (month_number 12) targets for six of Dionne Rerrie's customers cut to the figures below, each customer's lines scaled pro-rata
-- (rounding remainder on its largest line). The freed amount (J$3,496,519.75) was added to Ruth Ann Lewis, spread pro-rata over all her December lines.
--   Champion Supermarket Falmouth C000000758  4,142,734.48 -> 3,150,000
--   Consumer Meat Plus            C000000942  3,880,293.05 -> 3,300,000
--   Orion Wholesale               C000003563  2,851,327.49 -> 2,200,000
--   Wagon Wholesale               C000002918  1,509,013.42 -> 1,000,000
--   AJT Chen Family               C000007003  1,264,263.41 ->   750,000
--   Chloe's Wholesale             C000000836  1,148,887.90 ->   900,000
-- Dionne 43,180,508.53 -> 39,683,988.78; Ruth Ann 15,400,736.28 -> 18,897,256.03; the company December total is unchanged.
-- Pre-edit rows for both people: budget_2026_dec_backup_20261214 (RLS on, no policies). A reload of budget_2026 WILL UNDO this: re-apply afterwards.
-- After the edit: select refresh_rep_cache_only(); select refresh_rep_customer_cache();   (refresh_store_targets() runs from cron)

create table public.budget_2026_dec_backup_20261214 as
  select * from public.budget_2026 where month_number = 12 and salesperson in ('Dionne Rerrie','Ruth Ann Lewis');
alter table public.budget_2026_dec_backup_20261214 enable row level security;

do $$
declare
  v_freed numeric; v_ruth_total numeric; v_new_total numeric; v_diff numeric; v_big bigint; r record;
begin
  create temp table tgt(customer_id text primary key, target numeric) on commit drop;
  insert into tgt values ('C000000758',3150000),('C000000942',3300000),('C000003563',2200000),
                         ('C000002918',1000000),('C000007003',750000),('C000000836',900000);

  select sum(b.budget) - sum(t.target) into v_freed from (
    select customer_id, sum(budget) budget from budget_2026 where salesperson='Dionne Rerrie' and month_number=12 and customer_id in (select customer_id from tgt) group by 1) b
    join tgt t using (customer_id);
  if v_freed is null or v_freed < 3000000 or v_freed > 4000000 then raise exception 'unexpected freed amount %', v_freed; end if;

  for r in select t.customer_id, t.target, sum(b.budget) cur from tgt t join budget_2026 b on b.customer_id=t.customer_id and b.salesperson='Dionne Rerrie' and b.month_number=12 group by 1,2 loop
    update budget_2026 b set budget = round(b.budget * r.target / r.cur, 2)
      where b.customer_id=r.customer_id and b.salesperson='Dionne Rerrie' and b.month_number=12;
    select coalesce(sum(budget),0) into v_new_total from budget_2026 where customer_id=r.customer_id and salesperson='Dionne Rerrie' and month_number=12;
    v_diff := r.target - v_new_total;
    if v_diff <> 0 then
      select id into v_big from budget_2026 where customer_id=r.customer_id and salesperson='Dionne Rerrie' and month_number=12 order by budget desc, id limit 1;
      update budget_2026 set budget = budget + v_diff where id = v_big;
    end if;
  end loop;

  select sum(budget) into v_ruth_total from budget_2026 where salesperson='Ruth Ann Lewis' and month_number=12;
  update budget_2026 set budget = round(budget + v_freed * budget / v_ruth_total, 2) where salesperson='Ruth Ann Lewis' and month_number=12;
  select sum(budget) into v_new_total from budget_2026 where salesperson='Ruth Ann Lewis' and month_number=12;
  v_diff := (v_ruth_total + v_freed) - v_new_total;
  if v_diff <> 0 then
    select id into v_big from budget_2026 where salesperson='Ruth Ann Lewis' and month_number=12 order by budget desc, id limit 1;
    update budget_2026 set budget = budget + v_diff where id = v_big;
  end if;
end $$;
