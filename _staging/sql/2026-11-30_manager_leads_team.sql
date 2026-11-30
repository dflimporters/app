-- Manager who leads a team (2026-11-30)
-- Elizabeth (Beth) Decasseres stays a manager but is now the North East team's
-- team leader: the BAs (and Christina Lindo, now a plain BA) have
-- team_lead_id = Beth. Managers could already do most TL things; the three
-- TL-only actions are opened to "an admin/manager who directly leads a team",
-- scoped to that team only (team_lead_id = any(tl_write_ids(me))):
--   * submit_tl_payroll       - weekly Days Worked payroll
--   * my_evaluations_to_sign / sign_evaluation - supervisor sign-off on BA self-evals
--   * get_days_worked(p_as_rep => own rep id) - the team-scoped view the form needs
-- Pay is unchanged: calc_tl_incentive only pays team_leader/tl_merch roles,
-- so a manager-led team earns no TL incentive.
-- Patches the live definitions in place (asserts each patch applied). Re-runnable.

create or replace function public.acts_as_tl(p_role text, p_rep uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select p_rep is not null and (
    p_role in ('team_leader','tl_merch')
    or (p_role in ('admin','manager')
        and exists (select 1 from reps r where r.team_lead_id = p_rep and r.active and r.id <> p_rep)));
$$;
revoke execute on function public.acts_as_tl(text, uuid) from public, anon, authenticated;

do $mig$
declare
  d text; n text;
  patch record;
begin
  for patch in
    select * from (values
      ('submit_tl_payroll',
       $a$if v_role not in ('team_leader','tl_merch') or v_me is null then$a$,
       $b$if not public.acts_as_tl(v_role, v_me) then$b$),
      ('my_evaluations_to_sign',
       $a$and v_role in ('team_leader','tl_merch')$a$,
       $b$and public.acts_as_tl(v_role, v_me)$b$),
      ('sign_evaluation',
       $a$e.filled_by_role = 'employee' and v_role in ('team_leader','tl_merch')$a$,
       $b$e.filled_by_role = 'employee' and public.acts_as_tl(v_role, v_me)$b$),
      ('get_days_worked',
       $a$if not exists (select 1 from reps where id = p_as_rep and active and role in ('team_leader','tl_merch')) then$a$,
       $b$if not exists (select 1 from reps where id = p_as_rep and active and role in ('team_leader','tl_merch'))
       and not (p_as_rep = v_me and public.acts_as_tl(v_role, v_me)) then$b$)
    ) v(fn, old_s, new_s)
  loop
    select pg_get_functiondef(p.oid) into d from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.proname = patch.fn;
    if d is null then raise exception 'function % not found', patch.fn; end if;
    if position(patch.new_s in d) > 0 then continue; end if;   -- already patched
    n := replace(d, patch.old_s, patch.new_s);
    if n = d then raise exception 'patch did not match in %', patch.fn; end if;
    execute n;
  end loop;
end $mig$;
