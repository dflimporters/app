-- Ruth Ann Lewis has left DFL (Scott, 23 Dec 2026): close the login, and let Shallet Marsh cover the back orders.
-- Scott approved applying this.
--
-- To undo:
--   delete from public.rep_cover where note = 'Ruth Ann Lewis left DFL; Shallet covers (Scott, 23 Dec 2026)';
--   update public.ss_hub_support set reps = array_remove(reps, 'Ruth Ann Lewis') where support = 'Althia';
--   update public.profiles set active = true where full_name = 'Ruth Ann Lewis';
--   update auth.users set banned_until = null where id in (select id from public.profiles where full_name = 'Ruth Ann Lewis');

-- 1. Shallet covers Ruth Ann (same mechanism as any territory cover)
insert into public.rep_cover (cover_rep_id, covered_rep_id, starts_on, note)
select s.id, r.id, (now() at time zone 'America/Jamaica')::date, 'Ruth Ann Lewis left DFL; Shallet covers (Scott, 23 Dec 2026)'
from public.reps s, public.reps r
where s.name = 'Shallet Marsh' and r.name = 'Ruth Ann Lewis'
  and not exists (select 1 from public.rep_cover c where c.cover_rep_id = s.id and c.covered_rep_id = r.id);

-- 2. My back orders only lists reps who sit under a support person
update public.ss_hub_support set reps = array_append(reps, 'Ruth Ann Lewis')
where support = 'Althia' and not ('Ruth Ann Lewis' = any (reps));

-- 3. Ruth Ann can no longer sign in
update public.profiles set active = false where full_name = 'Ruth Ann Lewis';
update auth.users set banned_until = '2100-01-01 00:00:00+00'
where id in (select id from public.profiles where full_name = 'Ruth Ann Lewis');
