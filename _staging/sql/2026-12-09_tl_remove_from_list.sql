-- TLs can remove people from their Days Worked & Payroll list (2026-12-09).
-- Asked when Jomo Thompson's Westmoreland list still showed Anna-kay Garby and
-- Aldane Stona (relief, no longer with the company). Two parts:
--
-- 1. tl_remove_from_list(p_rep_id): a TL (or full co-TL) removes someone from
--    their list. Clears reps.team_lead_id if it points at one of the caller's
--    teams, and records a tl_hidden_staff row so a relief BA who only shows via
--    old visits at the team's stores drops off too. If that person logs a NEW
--    visit at the team's stores after the removal, they reappear (they're working
--    there again). Nothing is deactivated or deleted — managers/admins still see
--    everyone and can put them back on a team as usual.
-- 2. _dw_scope: the visit-log path now needs the relief BA to be active, and
--    skips people the TL removed (unless they visited after removal).
--
-- Plus the one-off: Anna-kay Garby and Aldane Stona deactivated (reps, profile,
-- relief_roster). Neither had unpaid relief_coverage rows.
-- Re-runnable.

create table if not exists public.tl_hidden_staff (
  tl_rep_id uuid not null references reps(id) on delete cascade,
  rep_id uuid not null references reps(id) on delete cascade,
  hidden_at timestamptz not null default now(),
  hidden_by uuid,
  hidden_by_name text,
  primary key (tl_rep_id, rep_id)
);
alter table public.tl_hidden_staff enable row level security;
revoke all on public.tl_hidden_staff from anon, authenticated;

create or replace function public._dw_scope(p_me uuid, p_all boolean, p_from date, p_to date, p_lead uuid[])
 returns uuid[] language sql stable security definer set search_path to 'public'
as $function$
  select coalesce(array_agg(distinct x), '{}') from (
    select r.id x from reps r
     where p_all and r.active and r.role in ('merchandiser','relief_merchandiser','tl_merch')
    union
    select r.id from reps r
     where not p_all and r.active and r.team_lead_id = any(p_lead) and r.id <> p_me
       and (r.role in ('merchandiser','relief_merchandiser') or (r.role = 'tl_merch' and public.is_co_tl(r.id)))
    union
    select v.user_id from merch_visit_log v
      join reps rr on rr.id = v.user_id and rr.role = 'relief_merchandiser' and rr.active
      join merchandiser_map mm on mm.customer_id = v.customer_id
      join reps t on t.name = mm.merchandiser_name and t.team_lead_id = any(p_lead)
     where not p_all and v.visit_date between p_from and p_to
       and not exists (select 1 from tl_hidden_staff h
                        where h.rep_id = v.user_id and h.tl_rep_id = any(p_lead)
                          and v.visit_date <= (h.hidden_at at time zone 'America/Jamaica')::date)
  ) s;
$function$;

create or replace function public.tl_remove_from_list(p_rep_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_me uuid; v_role text; v_name text; v_leads uuid[]; v_r reps; v_today date := (now() at time zone 'America/Jamaica')::date;
begin
  select p.rep_id, p.role, r.name into v_me, v_role, v_name
    from profiles p left join reps r on r.id = p.rep_id
   where p.id = auth.uid() and p.active;
  if v_role not in ('team_leader','tl_merch') or v_me is null then
    raise exception 'Only team leaders can remove people from their list' using errcode = '42501';
  end if;
  v_leads := tl_write_ids(v_me);
  select * into v_r from reps where id = p_rep_id;
  if v_r.id is null or v_r.id = v_me then raise exception 'Person not found'; end if;
  if not (v_r.id = any(_dw_scope(v_me, false, v_today - 70, v_today, v_leads))) then
    raise exception '% is not on your list', v_r.name using errcode = '42501';
  end if;

  update reps set team_lead_id = null where id = v_r.id and team_lead_id = any(v_leads);
  insert into tl_hidden_staff (tl_rep_id, rep_id, hidden_by, hidden_by_name)
  select l, v_r.id, auth.uid(), v_name from unnest(v_leads) l
  on conflict (tl_rep_id, rep_id) do update
     set hidden_at = now(), hidden_by = excluded.hidden_by, hidden_by_name = excluded.hidden_by_name;
  return jsonb_build_object('rep_id', v_r.id, 'name', v_r.name);
end $function$;
revoke all on function public.tl_remove_from_list(uuid) from public, anon;
grant execute on function public.tl_remove_from_list(uuid) to authenticated;

-- One-off: no longer with the company.
update reps set active = false where id in ('4cbb0084-8857-411a-978d-f67fa3c782ac', 'f9d5902c-70e2-4112-a9eb-b9eff36df14f');
update profiles set active = false where rep_id in ('4cbb0084-8857-411a-978d-f67fa3c782ac', 'f9d5902c-70e2-4112-a9eb-b9eff36df14f');
update relief_roster set active = false, updated_at = now() where rep_id in ('4cbb0084-8857-411a-978d-f67fa3c782ac', 'f9d5902c-70e2-4112-a9eb-b9eff36df14f');
