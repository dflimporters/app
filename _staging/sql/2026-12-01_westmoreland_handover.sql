-- Westmoreland handover (runs 2026-12-01 08:20 Jamaica = 13:20 UTC)
-- Deliberately AFTER cron send-merch-payroll-email (13:00 UTC on the 1st):
-- calc_tl_incentive builds teams from the CURRENT roster, so moving the team
-- before the email would pay Coliesha's November TL incentive to Jomo.
-- Jomo Thompson (tl_merch) becomes TL of Coliesha Smith's South West
-- (Westmoreland) team. Coliesha stays a TL (tl_merch) with no team for now.
--   * every active rep reporting to Coliesha (except Jomo) -> team_lead_id = Jomo
--   * Jomo's own team_lead_id -> null (he is the area TL now, like the others;
--     otherwise calc_tl_incentive would fold his team into Coliesha's pool)
--   * pending route requests addressed to Coliesha -> Jomo
--   * Jomo's view-only co-lead row is deleted (he is an ordinary tl_merch now:
--     TL incentive starts, his full-time BA roster row goes inactive via
--     sync_relief_roster_full_time)
-- Idempotent. A one-shot pg_cron job runs it and then unschedules itself.

create or replace function public._handover_westmoreland_2026_12_01()
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_col  uuid := 'a0583273-5273-4073-9c29-9c137dc295b0';  -- Coliesha Smith
  v_jomo uuid := '13746d22-890d-4ba7-8174-b53e11701152';  -- Jomo Thompson
  n_team int; n_req int; n_co int;
begin
  update reps set team_lead_id = v_jomo
   where team_lead_id = v_col and active and id <> v_jomo;
  get diagnostics n_team = row_count;

  update reps set team_lead_id = null where id = v_jomo and team_lead_id = v_col;

  update merch_route_requests set team_lead_rep_id = v_jomo
   where team_lead_rep_id = v_col and status = 'pending';
  get diagnostics n_req = row_count;

  delete from tl_co_leads where co_tl_rep_id = v_jomo and tl_rep_id = v_col;
  get diagnostics n_co = row_count;

  perform sync_relief_roster_full_time(v_jomo);

  return jsonb_build_object('moved', n_team, 'route_requests', n_req, 'co_lead_rows_deleted', n_co);
end $$;
revoke execute on function public._handover_westmoreland_2026_12_01() from public, anon, authenticated;

select cron.schedule('westmoreland-handover-2026-12-01', '20 13 1 12 *', $job$
  select public._handover_westmoreland_2026_12_01();
  select cron.unschedule('westmoreland-handover-2026-12-01');
$job$);
