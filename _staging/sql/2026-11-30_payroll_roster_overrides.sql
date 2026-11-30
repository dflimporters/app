-- Payroll roster overrides (2026-11-30)
-- calc_tl_incentive / get_merch_payroll used the CURRENT roster for every
-- period, so a team change on 30 Nov or 1 Dec rewrote who led whom in
-- November's pay. Now both read roster_for_period(p_period): the live roster
-- with any payroll_roster_overrides rows for that period applied (role and
-- team_lead_id), plus payroll_co_lead_overrides added to the co-TL set.
-- No override rows for a period = exactly the old behaviour.
--
-- November 2026 is pinned to the teams as they were all month:
--   * North East: Christina Lindo = TL (tl_merch) of her 6 BAs
--     (since 30 Nov the live roster has them, and Christina, under Beth)
--   * Westmoreland: Coliesha Smith = TL; Jomo Thompson reports to her and is a
--     view-only co-TL (the 1 Dec 13:20 UTC handover moves the team to Jomo)
-- So the 1 Dec payroll email, and any later manual pull of 202611 from the
-- dashboard, pays November as it was. The live roster is never touched.
-- Re-runnable.

create table if not exists public.payroll_roster_overrides (
  period       text not null,
  rep_id       uuid not null references public.reps(id) on delete cascade,
  role         text not null,
  team_lead_id uuid references public.reps(id),
  note         text,
  created_at   timestamptz not null default now(),
  primary key (period, rep_id)
);
create table if not exists public.payroll_co_lead_overrides (
  period       text not null,
  co_tl_rep_id uuid not null references public.reps(id) on delete cascade,
  tl_rep_id    uuid not null references public.reps(id) on delete cascade,
  note         text,
  created_at   timestamptz not null default now(),
  primary key (period, co_tl_rep_id, tl_rep_id)
);
alter table public.payroll_roster_overrides  enable row level security;
alter table public.payroll_co_lead_overrides enable row level security;
revoke all on public.payroll_roster_overrides, public.payroll_co_lead_overrides from anon, authenticated;

create or replace function public.roster_for_period(p_period text)
returns setof public.reps language sql stable security definer set search_path to 'public' as $$
  select (case when o.rep_id is null then r
               else jsonb_populate_record(r, jsonb_build_object('role', o.role, 'team_lead_id', o.team_lead_id)) end).*
    from reps r
    left join payroll_roster_overrides o on o.rep_id = r.id and o.period = p_period
   where r.active;
$$;
revoke execute on function public.roster_for_period(text) from public, anon, authenticated;

-- Patch the two payroll functions in place (asserts each patch applied).
do $mig$
declare d text; n text; patch record;
begin
  for patch in
    select * from (values
      ('calc_tl_incentive',
       $a$with r as (select * from reps where active),$a$,
       $b$with r as (select * from public.roster_for_period(p_period)),$b$),
      ('calc_tl_incentive',
       $a$co as (select distinct c.co_tl_rep_id as id from tl_co_leads c),$a$,
       $b$co as (select c.co_tl_rep_id as id from tl_co_leads c
          union select o.co_tl_rep_id from payroll_co_lead_overrides o where o.period = p_period),$b$),
      ('get_merch_payroll',
       $a$with r as (select * from reps where active),$a$,
       $b$with r as (select * from public.roster_for_period(p_period)),$b$)
    ) v(fn, old_s, new_s)
  loop
    select pg_get_functiondef(p.oid) into d from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.proname = patch.fn;
    if position(patch.new_s in d) > 0 then continue; end if;
    n := replace(d, patch.old_s, patch.new_s);
    if n = d then raise exception 'patch did not match in %', patch.fn; end if;
    execute n;
  end loop;
end $mig$;

-- November 2026 as it was
insert into public.payroll_roster_overrides (period, rep_id, role, team_lead_id, note) values
  -- North East
  ('202611','d056d5e2-d496-4db3-8c0d-eebba043e41d','tl_merch',    null,                                   'Christina Lindo: NE TL all November'),
  ('202611','92fe9453-2574-476e-808e-d0b76df30584','merchandiser','d056d5e2-d496-4db3-8c0d-eebba043e41d','Chad Wayne Reid'),
  ('202611','952d241d-90fa-4e64-b305-5e807a3bf8e7','merchandiser','d056d5e2-d496-4db3-8c0d-eebba043e41d','Dayna Henry'),
  ('202611','1f7af9b7-5a58-455b-855d-6d02fe92e792','merchandiser','d056d5e2-d496-4db3-8c0d-eebba043e41d','Diana Dyer'),
  ('202611','3eceb736-3303-4551-964f-fe5f63bae9fa','merchandiser','d056d5e2-d496-4db3-8c0d-eebba043e41d','Latoya Gray'),
  ('202611','407a9676-9386-466c-a5ae-a540061513eb','merchandiser','d056d5e2-d496-4db3-8c0d-eebba043e41d','Ravaughn Willocks'),
  ('202611','ba510fcf-e2c5-449d-bd75-9382eb9064d3','merchandiser','d056d5e2-d496-4db3-8c0d-eebba043e41d','Richard Wheeler'),
  -- Westmoreland
  ('202611','a0583273-5273-4073-9c29-9c137dc295b0','tl_merch',           null,                                   'Coliesha Smith: Westmoreland TL all November'),
  ('202611','13746d22-890d-4ba7-8174-b53e11701152','tl_merch',           'a0583273-5273-4073-9c29-9c137dc295b0','Jomo Thompson (co-TL, view only)'),
  ('202611','d11a8627-ac3a-4d89-ae0d-408210845c76','merchandiser',       'a0583273-5273-4073-9c29-9c137dc295b0','Alister Forbes'),
  ('202611','94a2aeec-c6e0-41ef-8be0-ea03c478936b','merchandiser',       'a0583273-5273-4073-9c29-9c137dc295b0','Andrea Jamieson'),
  ('202611','67032003-153c-4ce2-a9de-a5748065d827','merchandiser',       'a0583273-5273-4073-9c29-9c137dc295b0','Felecia Ebanks'),
  ('202611','2483b9ab-b0ea-40cb-805e-9317cd65412c','merchandiser',       'a0583273-5273-4073-9c29-9c137dc295b0','Georgia Lloyd'),
  ('202611','6a667767-ea6d-4f57-995d-0e8cabea25fe','merchandiser',       'a0583273-5273-4073-9c29-9c137dc295b0','Shanique Salmon'),
  ('202611','8621140f-e6ef-4f8f-8bdf-f03560e39ab6','merchandiser',       'a0583273-5273-4073-9c29-9c137dc295b0','Trecia Harley'),
  ('202611','f9d5902c-70e2-4112-a9eb-b9eff36df14f','relief_merchandiser','a0583273-5273-4073-9c29-9c137dc295b0','Aldane Stona'),
  ('202611','4cbb0084-8857-411a-978d-f67fa3c782ac','relief_merchandiser','a0583273-5273-4073-9c29-9c137dc295b0','Anna-kay Garby'),
  ('202611','889481d8-a609-4fc6-abb4-3b26bca6d10d','relief_merchandiser','a0583273-5273-4073-9c29-9c137dc295b0','Anthony Myles'),
  ('202611','8adfb7a3-06f0-4bbb-81d7-34b1242a10ea','relief_merchandiser','a0583273-5273-4073-9c29-9c137dc295b0','Chantoy Cunningham'),
  ('202611','259f4b6e-2861-4604-88a0-0b3edc3e7a33','relief_merchandiser','a0583273-5273-4073-9c29-9c137dc295b0','N''kashie Baker')
on conflict (period, rep_id) do update set role = excluded.role, team_lead_id = excluded.team_lead_id, note = excluded.note;

insert into public.payroll_co_lead_overrides (period, co_tl_rep_id, tl_rep_id, note) values
  ('202611','13746d22-890d-4ba7-8174-b53e11701152','a0583273-5273-4073-9c29-9c137dc295b0','Jomo co-TL of Coliesha all November')
on conflict do nothing;
