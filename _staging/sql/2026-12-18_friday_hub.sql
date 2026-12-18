-- Friday Meeting Hub: tables, access rules and save functions.
-- NOT YET APPLIED to the live project. Additive only: new tables fm_*, new functions fm_*. Nothing existing is changed.
-- The weekly flags themselves (fm_flag, fm_refresh) come in a second file; this file is everything people write.
-- Access: Scott (price approver) sees and can edit all seven pages. Each of the seven people sees only their own page,
-- looked up through profiles.rep_id -> fm_people.rep_id. Read-only viewers (purchasing, MD) are rows in fm_viewers.
-- All access is through the functions below. The tables have RLS on and no client grants.

create table if not exists fm_people (
  person_key   text primary key,
  name         text not null,
  kind         text not null check (kind in ('cm','kam')),
  manager_name text,               -- cmd_cm.manager, for category managers
  salesperson  text,               -- kam_cust_cache.salesperson, for key account managers
  rep_id       uuid references reps(id),
  slot_min     int  not null default 7,
  sort         int  not null default 0
);
insert into fm_people (person_key, name, kind, manager_name, salesperson, rep_id, sort) values
  ('matthew','Matthew Decasseres','cm','Matthew Decasseres',null,'6d94eb86-48b7-4ab0-9a6e-23ab3fe03f35',1),
  ('rejene','Rejene Henry','cm','Rejene Henry',null,'06ec2f21-6b30-45ed-9560-83be76eb6cf0',2),
  ('travis','Travis Decasseres','cm','Travis Decasseres',null,'066701c5-b1c4-4600-938f-5d5d1164cf82',3),
  ('trebor','Trebor Sergeant','cm','Trebor Sergeant',null,'836e2e14-aaa7-4c55-a26c-fe6359aa2b34',4),
  ('andrea','Andrea Skelton','kam',null,'Andrea Skelton','425162c4-f5ac-4689-b8f7-af2c919bbb44',5),
  ('damita','Damita Samuels-Foster','kam',null,'Damita Samuels-Foster','943e46c8-9f2a-4811-9f73-8e4464b947cc',6),
  ('shallet','Shallet Marsh','kam',null,'Shallet%','031a31a5-15f5-4046-86f5-d5b8639fe9db',7)
on conflict (person_key) do nothing;

-- Read-only people who may open the Friday view (purchasing, the MD). Add a row to let someone in.
create table if not exists fm_viewers (user_id uuid primary key references profiles(id), note text);

-- The Friday of the meeting week. Thursday and Friday both belong to that Friday's week.
create or replace function fm_week(p_d date default (now() at time zone 'America/Jamaica')::date) returns date
language sql immutable as $$ select p_d + ((5 - extract(dow from p_d)::int + 7) % 7) $$;

-- What you write. One row per person, week and flag. flag_key is stable week to week so a plan carries over.
create table if not exists fm_plan (
  week_start date not null, person_key text not null references fm_people, flag_key text not null,
  plan_text text not null default '', due date, offline boolean not null default false, offline_date date,
  updated_by uuid, updated_at timestamptz not null default now(),
  primary key (week_start, person_key, flag_key));
-- Accepted levels: the flag stops until the metric falls below baseline minus the tolerance, or the acceptance expires.
create table if not exists fm_accept (
  person_key text not null references fm_people, flag_key text not null,
  label text not null check (label in ('Accept as new normal','Write off','Customer lost')),
  note text not null default '', baseline numeric, tolerance numeric,
  accepted_on date not null default (now() at time zone 'America/Jamaica')::date,
  expires_on date not null default ((now() at time zone 'America/Jamaica')::date + 91),
  active boolean not null default true, updated_by uuid,
  primary key (person_key, flag_key));
create table if not exists fm_push (
  week_start date not null, person_key text not null references fm_people, push_text text not null default '', due date,
  updated_by uuid, updated_at timestamptz not null default now(), primary key (week_start, person_key));
create table if not exists fm_note (
  week_start date not null, person_key text not null references fm_people, tag text not null default '',
  note_text text not null default '', needs_decision boolean not null default false,
  updated_by uuid, updated_at timestamptz not null default now(), primary key (week_start, person_key));
create table if not exists fm_qpush (
  quarter text not null, person_key text not null references fm_people, n int not null check (n between 1 and 3),
  push_text text not null default '', due date, updated_by uuid, updated_at timestamptz not null default now(),
  primary key (quarter, person_key, n));

do $$ declare t text; begin
  foreach t in array array['fm_people','fm_viewers','fm_plan','fm_accept','fm_push','fm_note','fm_qpush'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anon, authenticated', t);
  end loop;
end $$;

-- Who is calling: 'head' (Scott), 'viewer', or a person_key (their own page only). Null = no access.
create or replace function fm_me() returns text
language sql stable security definer set search_path = public as $$
  select case
    when coalesce(is_price_approver(), false) then 'head'
    when exists (select 1 from fm_viewers v where v.user_id = auth.uid()) then 'viewer'
    else (select fp.person_key from fm_people fp join profiles p on p.rep_id = fp.rep_id where p.id = auth.uid() and p.active limit 1)
  end $$;

-- May the caller change this person's page? Head: any. A person: their own. Viewer: none.
create or replace function fm_can_write(p_person text) returns boolean
language sql stable security definer set search_path = public as $$
  select fm_me() = 'head' or fm_me() = p_person $$;

create or replace function fm_can_read(p_person text) returns boolean
language sql stable security definer set search_path = public as $$
  select fm_me() in ('head','viewer') or fm_me() = p_person $$;

create or replace function fm_assert_write(p_person text) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not fm_can_write(p_person) then raise exception 'not allowed' using errcode = '42501'; end if;
end $$;

-- Who the caller is and which pages they may open. The page calls this first.
create or replace function fm_whoami() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me text := fm_me();
begin
  if me is null then raise exception 'not allowed' using errcode = '42501'; end if;
  return jsonb_build_object('me', me, 'week', fm_week(),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('key', person_key, 'name', name, 'kind', kind, 'slot', slot_min) order by sort), '[]')
               from fm_people where me in ('head','viewer') or person_key = me));
end $$;

-- Everything written for one person and week, in one call. Head and viewers may read any person; others only themselves.
create or replace function fm_get_written(p_person text, p_week date default fm_week()) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not fm_can_read(p_person) then raise exception 'not allowed' using errcode = '42501'; end if;
  return jsonb_build_object(
    'plans',  (select coalesce(jsonb_object_agg(flag_key, jsonb_build_object('text', plan_text, 'due', due, 'offline', offline, 'offline_date', offline_date)), '{}')
               from fm_plan where person_key = p_person and week_start = p_week),
    'accepted', (select coalesce(jsonb_object_agg(flag_key, jsonb_build_object('label', label, 'note', note, 'baseline', baseline, 'on', accepted_on, 'expires', expires_on)), '{}')
               from fm_accept where person_key = p_person and active and expires_on >= p_week),
    'push',   (select to_jsonb(x) - 'person_key' - 'week_start' from (select push_text as text, due, person_key, week_start from fm_push where person_key = p_person and week_start = p_week) x),
    'note',   (select to_jsonb(x) from (select tag, note_text as text, needs_decision as decision from fm_note where person_key = p_person and week_start = p_week) x),
    'qpush',  (select coalesce(jsonb_agg(jsonb_build_object('n', n, 'text', push_text, 'due', due) order by n), '[]')
               from fm_qpush where person_key = p_person and quarter = to_char(p_week, 'YYYY') || 'Q' || extract(quarter from p_week)::int));
end $$;

create or replace function fm_save_plan(p_person text, p_flag text, p_text text, p_due date, p_week date default fm_week()) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform fm_assert_write(p_person);
  insert into fm_plan (week_start, person_key, flag_key, plan_text, due, updated_by) values (p_week, p_person, p_flag, coalesce(p_text,''), p_due, auth.uid())
  on conflict (week_start, person_key, flag_key) do update set plan_text = excluded.plan_text, due = excluded.due, updated_by = auth.uid(), updated_at = now();
end $$;

create or replace function fm_set_offline(p_person text, p_flag text, p_on boolean, p_date date default null, p_week date default fm_week()) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform fm_assert_write(p_person);
  insert into fm_plan (week_start, person_key, flag_key, offline, offline_date, updated_by) values (p_week, p_person, p_flag, p_on, p_date, auth.uid())
  on conflict (week_start, person_key, flag_key) do update set offline = excluded.offline, offline_date = excluded.offline_date, updated_by = auth.uid(), updated_at = now();
end $$;

-- p_on = false undoes an acceptance. Baseline and tolerance come from the page (the metric today, and how far it may fall).
create or replace function fm_set_accept(p_person text, p_flag text, p_on boolean, p_label text default null, p_note text default '', p_baseline numeric default null, p_tolerance numeric default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform fm_assert_write(p_person);
  if not p_on then
    update fm_accept set active = false, updated_by = auth.uid() where person_key = p_person and flag_key = p_flag;
    return;
  end if;
  insert into fm_accept (person_key, flag_key, label, note, baseline, tolerance, updated_by) values (p_person, p_flag, p_label, coalesce(p_note,''), p_baseline, p_tolerance, auth.uid())
  on conflict (person_key, flag_key) do update set label = excluded.label, note = excluded.note, baseline = excluded.baseline, tolerance = excluded.tolerance,
    accepted_on = (now() at time zone 'America/Jamaica')::date, expires_on = (now() at time zone 'America/Jamaica')::date + 91, active = true, updated_by = auth.uid();
end $$;

create or replace function fm_save_accept_note(p_person text, p_flag text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform fm_assert_write(p_person);
  update fm_accept set note = coalesce(p_note,''), updated_by = auth.uid() where person_key = p_person and flag_key = p_flag;
end $$;

create or replace function fm_save_push(p_person text, p_text text, p_due date, p_week date default fm_week()) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform fm_assert_write(p_person);
  insert into fm_push (week_start, person_key, push_text, due, updated_by) values (p_week, p_person, coalesce(p_text,''), p_due, auth.uid())
  on conflict (week_start, person_key) do update set push_text = excluded.push_text, due = excluded.due, updated_by = auth.uid(), updated_at = now();
end $$;

create or replace function fm_save_note(p_person text, p_tag text, p_text text, p_decision boolean, p_week date default fm_week()) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform fm_assert_write(p_person);
  insert into fm_note (week_start, person_key, tag, note_text, needs_decision, updated_by) values (p_week, p_person, coalesce(p_tag,''), coalesce(p_text,''), coalesce(p_decision,false), auth.uid())
  on conflict (week_start, person_key) do update set tag = excluded.tag, note_text = excluded.note_text, needs_decision = excluded.needs_decision, updated_by = auth.uid(), updated_at = now();
end $$;

create or replace function fm_save_qpush(p_person text, p_n int, p_text text, p_due date, p_week date default fm_week()) returns void
language plpgsql security definer set search_path = public as $$
declare q text := to_char(p_week, 'YYYY') || 'Q' || extract(quarter from p_week)::int;
begin
  perform fm_assert_write(p_person);
  insert into fm_qpush (quarter, person_key, n, push_text, due, updated_by) values (q, p_person, p_n, coalesce(p_text,''), p_due, auth.uid())
  on conflict (quarter, person_key, n) do update set push_text = excluded.push_text, due = excluded.due, updated_by = auth.uid(), updated_at = now();
end $$;

-- Thursday-night progress for Scott: who has written how much. Head only.
create or replace function fm_progress(p_week date default fm_week()) returns table (person_key text, plans_written int, accepted int, offline int, push_written boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if fm_me() not in ('head','viewer') then raise exception 'not allowed' using errcode = '42501'; end if;
  return query select fp.person_key,
    (select count(*)::int from fm_plan x where x.person_key = fp.person_key and x.week_start = p_week and x.plan_text <> ''),
    (select count(*)::int from fm_accept a where a.person_key = fp.person_key and a.active and a.expires_on >= p_week),
    (select count(*)::int from fm_plan x where x.person_key = fp.person_key and x.week_start = p_week and x.offline),
    exists (select 1 from fm_push q where q.person_key = fp.person_key and q.week_start = p_week and q.push_text <> '')
  from fm_people fp order by fp.sort;
end $$;

do $$ declare f text; begin
  foreach f in array array['fm_me()','fm_can_write(text)','fm_can_read(text)','fm_assert_write(text)','fm_whoami()','fm_get_written(text,date)',
    'fm_save_plan(text,text,text,date,date)','fm_set_offline(text,text,boolean,date,date)','fm_set_accept(text,text,boolean,text,text,numeric,numeric)',
    'fm_save_accept_note(text,text,text)','fm_save_push(text,text,date,date)','fm_save_note(text,text,text,boolean,date)','fm_save_qpush(text,int,text,date,date)','fm_progress(date)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
