-- AR for someone covering a territory (rep_cover). Re-runnable. Applied as migration ar_my_rep_code_covers_territory.
--
-- Every AR table (ar_aging_rows, ar_aging_snapshots, ar_payments, ar_month_targets, ar_month_target_docs_mat) and
-- ar_can_access_doc() decide "whose rows may this person read" through ONE function, ar_my_rep_code(), which only knew
-- the signed-in person's own roster row. So a team leader filling in for a rep (Orian Bernard for Sheldon Brown) saw
-- the rep's targets and customers but none of their AR.
--
-- Now: your own salesperson code if you have one (unchanged for every rep and manager); otherwise the code of the rep
-- you are currently covering (rep_cover, within starts_on..ends_on). The covered rep need not still be active - the
-- usual reason for a cover is that they have gone. Someone with neither still gets null and sees no AR.

create or replace function public.ar_my_rep_code()
returns text
language sql
stable
security definer
set search_path to 'public'
as $$
  select coalesce(
    (select r.salesperson_id
       from public.profiles p
       join public.reps r on r.id = p.rep_id
      where p.id = auth.uid() and p.active = true and r.active = true and r.salesperson_id is not null),
    (select r.salesperson_id
       from public.profiles p
       join public.rep_cover c on c.cover_rep_id = p.rep_id
       join public.reps r on r.id = c.covered_rep_id
      where p.id = auth.uid() and p.active = true
        and current_date >= c.starts_on and (c.ends_on is null or current_date <= c.ends_on)
        and r.salesperson_id is not null
      order by c.starts_on, r.name
      limit 1));
$$;
