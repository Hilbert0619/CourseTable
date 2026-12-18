-- More for the user's agent (0.8.1, docs/agent-api.md, docs/design-0.8.md §5): besides reading and adding to-dos, a
-- token can be allowed to edit and complete to-dos, add and edit courses (with the term and the bell schedule), add
-- and edit exams, and delete. Every change the agent makes is logged in agent_activity, which the app lists, and
-- the owner can undo it from the app (undo_agent_activity). Tokens can expire, and their permissions can be changed
-- after they are made.
--
-- Writes go through one function, agent_apply(token, operations), called by the agent-write Edge Function: up to 50
-- operations, all or nothing, with an optional dry run. Rows the agent writes get edited_at = now(), so they reach
-- the phone at its next sync like an edit from another device.

-- ---------------------------------------------------------------------------------------------
-- Tokens: permissions and expiry.

alter table public.agent_tokens drop constraint agent_tokens_scopes_check;
alter table public.agent_tokens add constraint agent_tokens_scopes_check
  check (scopes <@ array['read', 'todo:write', 'todo:edit', 'timetable:write', 'exam:write', 'delete']::text[]
         and 'read' = any (scopes));
alter table public.agent_tokens add column expires_at timestamptz;
comment on column public.agent_tokens.scopes is
  'read (always); todo:write add to-dos; todo:edit edit, complete and reopen to-dos; timetable:write add and edit '
  'courses, the term and the bell schedule; exam:write add and edit exams; delete delete to-dos, courses and exams.';
comment on column public.agent_tokens.expires_at is 'After this the token stops working; null: never.';
grant select (expires_at) on public.agent_tokens to authenticated;

-- The known permissions, 'read' always included, sorted; an unknown one is an error.
create function public.agent_clean_scopes(requested text[]) returns text[]
language plpgsql immutable set search_path = '' as $$
declare
  known constant text[] := array['read', 'todo:write', 'todo:edit', 'timetable:write', 'exam:write', 'delete'];
  unknown text[];
begin
  unknown := array(select s from unnest(coalesce(requested, '{}')) s where s <> all (known));
  if cardinality(unknown) > 0 then
    raise exception 'unknown permission %; known: %', array_to_string(unknown, ', '), array_to_string(known, ', ')
      using errcode = '22023';
  end if;
  return array(select distinct s from unnest(array['read'] || coalesce(requested, '{}')) s order by 1);
end
$$;
revoke all on function public.agent_clean_scopes(text[]) from public, anon, authenticated;

drop function public.create_agent_token(text, text[]);

-- A new token for the signed-in user: returned once, stored as a hash. At most 10 in use (not revoked or expired).
create function public.create_agent_token(token_name text, token_scopes text[] default '{read}', expires_in_days integer default null)
returns table (id uuid, token text, prefix text, scopes text[], expires_at timestamptz)
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  new_token text;
  new_scopes text[];
  new_expiry timestamptz;
  new_id uuid;
begin
  if uid is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if (select count(*) from public.agent_tokens t
      where t.user_id = uid and t.revoked_at is null and (t.expires_at is null or t.expires_at > now())) >= 10 then
    raise exception 'too many tokens: revoke one first' using errcode = '54000';
  end if;
  if expires_in_days is not null and (expires_in_days < 1 or expires_in_days > 365) then
    raise exception 'expires_in_days is 1–365, or null for never' using errcode = '22023';
  end if;
  new_scopes := public.agent_clean_scopes(token_scopes);
  new_expiry := case when expires_in_days is null then null else now() + make_interval(days => expires_in_days) end;
  new_token := 'ctk_' || rtrim(translate(encode(extensions.gen_random_bytes(32), 'base64'), '+/', '-_'), '=');
  insert into public.agent_tokens (user_id, name, token_hash, prefix, scopes, expires_at)
  values (uid, btrim(token_name), sha256(convert_to(new_token, 'UTF8')), left(new_token, 10), new_scopes, new_expiry)
  returning agent_tokens.id into new_id;
  return query select new_id, new_token, left(new_token, 10), new_scopes, new_expiry;
end
$$;

-- Changes what a token in use may do (the app's token screen).
create function public.update_agent_token(token_id uuid, token_scopes text[]) returns text[]
language plpgsql security definer set search_path = '' as $$
declare
  new_scopes text[] := public.agent_clean_scopes(token_scopes);
begin
  if auth.uid() is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  update public.agent_tokens set scopes = new_scopes
  where id = token_id and user_id = auth.uid() and revoked_at is null;
  if not found then
    raise exception 'no such token in use' using errcode = 'P0002';
  end if;
  return new_scopes;
end
$$;

-- The owner, id, name and scopes of a token in use (not revoked or expired); marks it used (at most once a minute).
drop function public.agent_token_owner(text);
create function public.agent_token_owner(agent_token text, out owner uuid, out token_scopes text[], out token_id uuid,
                                         out token_name text)
language plpgsql security definer set search_path = '' as $$
begin
  select t.id, t.user_id, t.scopes, t.name into token_id, owner, token_scopes, token_name
  from public.agent_tokens t
  where t.token_hash = sha256(convert_to(coalesce(agent_token, ''), 'UTF8')) and t.revoked_at is null
    and (t.expires_at is null or t.expires_at > now());
  if owner is null then
    raise exception 'invalid agent token' using errcode = '28000';
  end if;
  update public.agent_tokens set last_used_at = now()
  where id = token_id and (last_used_at is null or last_used_at < now() - interval '1 minute');
end
$$;

-- ---------------------------------------------------------------------------------------------
-- What the agent changed, for the app's activity list and undo. Kept 90 days.

create table public.agent_activity (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  token_id uuid references public.agent_tokens (id) on delete set null,
  token_name text not null default '',
  -- The operations of one call share it.
  batch_id uuid not null,
  created_at timestamptz not null default now(),
  op text not null check (op in ('create', 'update', 'delete', 'complete', 'reopen', 'set')),
  item_type text not null check (item_type in ('todo', 'course', 'exam', 'term', 'periods')),
  item_id text not null,
  -- A short line for the list, e.g. the course's or to-do's name.
  summary text not null default '',
  -- The row before and after (to_jsonb of the table's row; for periods {"periods": [...], "edited_at": …}).
  before jsonb,
  after jsonb,
  undone_at timestamptz
);
create index agent_activity_user_created_idx on public.agent_activity (user_id, created_at desc);
alter table public.agent_activity enable row level security;
create policy "Read your own agent activity" on public.agent_activity for select to authenticated
  using (user_id = (select auth.uid()));
revoke all on public.agent_activity from anon, authenticated;
grant select on public.agent_activity to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Reading the agent's fields (all raise 22023 with the field's name, which the API answers as 400).

-- Checks that `fields` is an object with only `allowed` keys.
create function public.agent_fields(fields jsonb, allowed text[]) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare
  unknown text[];
begin
  if fields is null or jsonb_typeof(fields) = 'null' then
    return '{}'::jsonb;
  end if;
  if jsonb_typeof(fields) <> 'object' then
    raise exception 'fields is an object' using errcode = '22023';
  end if;
  unknown := array(select k from jsonb_object_keys(fields) k where k <> all (allowed) order by 1);
  if cardinality(unknown) > 0 then
    raise exception 'unknown field %; allowed: %', array_to_string(unknown, ', '), array_to_string(allowed, ', ')
      using errcode = '22023';
  end if;
  return fields;
end
$$;

-- Text: null reads as ''.
create function public.agent_text(fields jsonb, field text, max_length integer) returns text
language plpgsql immutable set search_path = '' as $$
declare
  value jsonb := fields -> field;
begin
  if value is null or jsonb_typeof(value) = 'null' then
    return '';
  end if;
  if jsonb_typeof(value) <> 'string' then
    raise exception '% is text', field using errcode = '22023';
  end if;
  if char_length(btrim(value #>> '{}')) > max_length then
    raise exception '% is at most % characters', field, max_length using errcode = '22023';
  end if;
  return btrim(value #>> '{}');
end
$$;

create function public.agent_int(fields jsonb, field text, low integer, high integer) returns integer
language plpgsql immutable set search_path = '' as $$
declare
  value jsonb := fields -> field;
  number numeric;
begin
  if value is null or jsonb_typeof(value) <> 'number' then
    raise exception '% is a whole number from % to %', field, low, high using errcode = '22023';
  end if;
  number := value::numeric;
  if number <> trunc(number) or number < low or number > high then
    raise exception '% is a whole number from % to %', field, low, high using errcode = '22023';
  end if;
  return number::integer;
end
$$;

create function public.agent_bool(fields jsonb, field text) returns boolean
language plpgsql immutable set search_path = '' as $$
begin
  if jsonb_typeof(fields -> field) <> 'boolean' then
    raise exception '% is true or false', field using errcode = '22023';
  end if;
  return (fields -> field)::boolean;
end
$$;

-- "YYYY-MM-DD"; null if the field is null.
create function public.agent_date(fields jsonb, field text) returns date
language plpgsql immutable set search_path = '' as $$
declare
  value jsonb := fields -> field;
begin
  if value is null or jsonb_typeof(value) = 'null' then
    return null;
  end if;
  if jsonb_typeof(value) <> 'string' or (value #>> '{}') !~ '^\d{4}-\d{2}-\d{2}$' then
    raise exception '% is a date, YYYY-MM-DD', field using errcode = '22023';
  end if;
  begin
    return (value #>> '{}')::date;
  exception when others then
    raise exception '% is not a real date', field using errcode = '22023';
  end;
end
$$;

-- "HH:MM" (24-hour); null if the field is null.
create function public.agent_time(fields jsonb, field text) returns time
language plpgsql immutable set search_path = '' as $$
declare
  value jsonb := fields -> field;
begin
  if value is null or jsonb_typeof(value) = 'null' then
    return null;
  end if;
  if jsonb_typeof(value) <> 'string' or (value #>> '{}') !~ '^([01]\d|2[0-3]):[0-5]\d$' then
    raise exception '% is a time, HH:MM (24-hour)', field using errcode = '22023';
  end if;
  return (value #>> '{}')::time;
end
$$;

-- A colour: the palette index 0–9 or its name (CourseKit CourseColors).
create function public.agent_color(fields jsonb, field text) returns smallint
language plpgsql immutable set search_path = '' as $$
declare
  names constant text[] := array['coral', 'orange', 'mustard', 'green', 'teal', 'blue', 'indigo', 'purple', 'pink', 'slate'];
  value jsonb := fields -> field;
  position integer;
begin
  if jsonb_typeof(value) = 'string' then
    position := array_position(names, lower(value #>> '{}'));
    if position is null then
      raise exception '% is 0–9 or one of %', field, array_to_string(names, ', ') using errcode = '22023';
    end if;
    return position - 1;
  end if;
  return public.agent_int(fields, field, 0, 9);
end
$$;

-- A course of this user that isn't deleted.
create function public.agent_course_id(fields jsonb, field text, uid uuid) returns uuid
language plpgsql stable set search_path = '' as $$
declare
  value jsonb := fields -> field;
  found_id uuid;
begin
  if value is null or jsonb_typeof(value) = 'null' then
    return null;
  end if;
  if jsonb_typeof(value) <> 'string' or (value #>> '{}') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception '% is a course id from agent-read', field using errcode = '22023';
  end if;
  select c.id into found_id from public.courses c
  where c.id = (value #>> '{}')::uuid and c.user_id = uid and c.deleted_at is null;
  if found_id is null then
    raise exception 'no course with % %', field, value #>> '{}' using errcode = 'P0002';
  end if;
  return found_id;
end
$$;

revoke all on function public.agent_fields(jsonb, text[]) from public, anon, authenticated;
revoke all on function public.agent_text(jsonb, text, integer) from public, anon, authenticated;
revoke all on function public.agent_int(jsonb, text, integer, integer) from public, anon, authenticated;
revoke all on function public.agent_bool(jsonb, text) from public, anon, authenticated;
revoke all on function public.agent_date(jsonb, text) from public, anon, authenticated;
revoke all on function public.agent_time(jsonb, text) from public, anon, authenticated;
revoke all on function public.agent_color(jsonb, text) from public, anon, authenticated;
revoke all on function public.agent_course_id(jsonb, text, uuid) from public, anon, authenticated;

-- The rows as the agent sees them (the same fields as agent_snapshot).
create function public.agent_course_json(c public.courses) returns jsonb
language sql stable set search_path = '' as $$
  select to_jsonb(c) - 'user_id' - 'edited_at' - 'updated_at' - 'deleted_at'
$$;

create function public.agent_exam_json(e public.exams) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', e.id, 'name', e.name, 'course_id', e.course_id, 'color', e.color, 'day', e.day,
                            'start_time', to_char(e.start_time, 'HH24:MI'), 'end_time', to_char(e.end_time, 'HH24:MI'),
                            'room', e.room, 'seat', e.seat, 'note', e.note)
$$;

create function public.agent_todo_json(d public.todos) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', d.id, 'title', d.title, 'notes', d.notes, 'due_date', d.due_date,
                            'due_time', to_char(d.due_time, 'HH24:MI'), 'after_course_id', d.after_course_id,
                            'completed_at', d.completed_at, 'is_highlighted', d.is_highlighted, 'source', d.source,
                            'created_at', d.created_at)
$$;

-- The bell schedule as [{"period_index", "start_time", "end_time"}] ("HH:MM").
create function public.agent_periods_json(uid uuid) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('period_index', p.period_index, 'start_time', to_char(p.start_time, 'HH24:MI'),
                                               'end_time', to_char(p.end_time, 'HH24:MI')) order by p.period_index), '[]')
  from public.period_times p where p.user_id = uid and p.deleted_at is null
$$;

revoke all on function public.agent_course_json(public.courses) from public, anon, authenticated;
revoke all on function public.agent_exam_json(public.exams) from public, anon, authenticated;
revoke all on function public.agent_todo_json(public.todos) from public, anon, authenticated;
revoke all on function public.agent_periods_json(uuid) from public, anon, authenticated;

-- Replaces the bell schedule with `periods` ([{"start_time", "end_time"}], 1–16, in order, not overlapping):
-- periods past the new end are marked deleted. Returns the new schedule.
create function public.agent_set_periods(uid uuid, periods jsonb) returns jsonb
language plpgsql set search_path = '' as $$
declare
  n integer;
  i integer;
  item jsonb;
  starts time;
  ends time;
  previous_end time;
begin
  if jsonb_typeof(periods) <> 'array' or jsonb_array_length(periods) not between 1 and 16 then
    raise exception 'periods is a list of 1–16 {"start_time", "end_time"}' using errcode = '22023';
  end if;
  n := jsonb_array_length(periods);
  for i in 0 .. n - 1 loop
    item := public.agent_fields(periods -> i, array['start_time', 'end_time', 'period_index']);
    starts := public.agent_time(item, 'start_time');
    ends := public.agent_time(item, 'end_time');
    if starts is null or ends is null or ends <= starts then
      raise exception 'period %: start_time and end_time, the end after the start', i + 1 using errcode = '22023';
    end if;
    if previous_end is not null and starts < previous_end then
      raise exception 'period % starts before period % ends', i + 1, i using errcode = '22023';
    end if;
    previous_end := ends;
    insert into public.period_times (user_id, period_index, start_time, end_time, edited_at, deleted_at)
    values (uid, i + 1, starts, ends, now(), null)
    on conflict (user_id, period_index) do update
      set start_time = excluded.start_time, end_time = excluded.end_time, edited_at = excluded.edited_at, deleted_at = null;
  end loop;
  update public.period_times set deleted_at = now(), edited_at = now()
  where user_id = uid and period_index > n and deleted_at is null;
  return public.agent_periods_json(uid);
end
$$;
revoke all on function public.agent_set_periods(uuid, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- One operation: {"op": …, "type": …, "id": …, "fields": {…}}. Checks the permission, writes, logs the change in
-- agent_activity and returns {"op", "type", "id", "item", "warnings"}.

create function public.agent_apply_one(uid uuid, scopes text[], token_id uuid, token_name text, batch uuid, operation jsonb)
returns jsonb
language plpgsql set search_path = '' as $$
declare
  v_op text;
  v_type text;
  v_id uuid;
  f jsonb;
  needed text;
  v_course public.courses;
  v_exam public.exams;
  v_todo public.todos;
  v_term public.terms;
  v_before jsonb;
  v_after jsonb;
  v_item jsonb;
  v_summary text;
  v_warnings text[] := '{}';
  v_count integer;
  v_zone text;
  v_overlap text;
begin
  if jsonb_typeof(operation) <> 'object' then
    raise exception 'each operation is an object: {"op", "type", "id", "fields"}' using errcode = '22023';
  end if;
  perform public.agent_fields(operation, array['op', 'type', 'id', 'fields']);
  v_op := operation ->> 'op';
  v_type := operation ->> 'type';
  if v_type is null or v_type not in ('todo', 'course', 'exam', 'term', 'periods') then
    raise exception 'type is todo, course, exam, term or periods' using errcode = '22023';
  end if;
  if v_op is null or v_op not in ('create', 'update', 'delete', 'complete', 'reopen', 'set') then
    raise exception 'op is create, update, delete, complete, reopen or set' using errcode = '22023';
  end if;
  if (v_type in ('term', 'periods')) <> (v_op = 'set') or (v_op in ('complete', 'reopen') and v_type <> 'todo') then
    raise exception 'no % for a %: term and periods take set; complete and reopen are for to-dos', v_op, v_type
      using errcode = '22023';
  end if;

  needed := case
    when v_op = 'delete' then 'delete'
    when v_type = 'todo' and v_op = 'create' then 'todo:write'
    when v_type = 'todo' then 'todo:edit'
    when v_type = 'exam' then 'exam:write'
    else 'timetable:write'
  end;
  if not (needed = any (scopes)) then
    raise exception 'this token may not % a % (it needs the % permission, which the owner can turn on in CourseTable)',
      v_op, v_type, needed using errcode = '42501';
  end if;

  if v_op in ('update', 'delete', 'complete', 'reopen') then
    if operation ->> 'id' is null or (operation ->> 'id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'id is the %''s id from agent-read', v_type using errcode = '22023';
    end if;
    v_id := (operation ->> 'id')::uuid;
  elsif operation ? 'id' then
    raise exception 'no id for %: the server makes it', v_op using errcode = '22023';
  end if;
  if v_op in ('delete', 'complete', 'reopen') and operation ? 'fields' then
    raise exception 'no fields for %', v_op using errcode = '22023';
  end if;

  -- Courses ----------------------------------------------------------------------------------------
  if v_type = 'course' then
    if v_op = 'create' then
      f := public.agent_fields(operation -> 'fields', array['name', 'teacher', 'room', 'weekday', 'start_period', 'length',
                               'first_week', 'last_week', 'odd_even', 'color', 'is_highlighted']);
      if not (f ? 'name' and f ? 'weekday' and f ? 'start_period') then
        raise exception 'a new course needs name, weekday and start_period' using errcode = '22023';
      end if;
      v_course.id := gen_random_uuid();
      v_course.teacher := '';
      v_course.room := '';
      v_course.length := 2;
      v_course.first_week := 1;
      v_course.last_week := coalesce((select t.weeks from public.terms t where t.id = uid and t.deleted_at is null), 20);
      v_course.odd_even := 'all';
      v_course.is_highlighted := false;
      -- The colour used least by the other courses.
      select n into v_course.color from generate_series(0, 9) n
      order by (select count(*) from public.courses c where c.user_id = uid and c.deleted_at is null and c.color = n), n
      limit 1;
    else
      select * into v_course from public.courses c where c.id = v_id and c.user_id = uid and c.deleted_at is null for update;
      if v_course.id is null then
        raise exception 'no course with id %', v_id using errcode = 'P0002';
      end if;
      v_before := to_jsonb(v_course);
      if v_op = 'update' then
        f := public.agent_fields(operation -> 'fields', array['name', 'teacher', 'room', 'weekday', 'start_period', 'length',
                                 'first_week', 'last_week', 'odd_even', 'color', 'is_highlighted']);
        if f = '{}'::jsonb then
          raise exception 'update needs fields' using errcode = '22023';
        end if;
      end if;
    end if;

    if v_op = 'delete' then
      update public.courses set deleted_at = now(), edited_at = now() where id = v_id returning * into v_course;
      v_item := jsonb_build_object('id', v_course.id, 'name', v_course.name, 'deleted', true);
    else
      if f ? 'name' then v_course.name := public.agent_text(f, 'name', 200); end if;
      if f ? 'teacher' then v_course.teacher := public.agent_text(f, 'teacher', 200); end if;
      if f ? 'room' then v_course.room := public.agent_text(f, 'room', 200); end if;
      if f ? 'weekday' then v_course.weekday := public.agent_int(f, 'weekday', 1, 7); end if;
      if f ? 'start_period' then v_course.start_period := public.agent_int(f, 'start_period', 1, 16); end if;
      if f ? 'length' then v_course.length := public.agent_int(f, 'length', 1, 16); end if;
      if f ? 'first_week' then v_course.first_week := public.agent_int(f, 'first_week', 1, 60); end if;
      if f ? 'last_week' then v_course.last_week := public.agent_int(f, 'last_week', 1, 60); end if;
      if f ? 'odd_even' then
        if f ->> 'odd_even' is null or f ->> 'odd_even' not in ('all', 'odd', 'even') then
          raise exception 'odd_even is all, odd or even' using errcode = '22023';
        end if;
        v_course.odd_even := f ->> 'odd_even';
      end if;
      if f ? 'color' then v_course.color := public.agent_color(f, 'color'); end if;
      if f ? 'is_highlighted' then v_course.is_highlighted := public.agent_bool(f, 'is_highlighted'); end if;
      if v_course.name = '' then
        raise exception 'name is 1–200 characters' using errcode = '22023';
      end if;
      if v_course.first_week > v_course.last_week then
        raise exception 'first_week (%) is after last_week (%)', v_course.first_week, v_course.last_week using errcode = '22023';
      end if;
      select count(*) into v_count from public.period_times p where p.user_id = uid and p.deleted_at is null;
      if v_course.start_period + v_course.length - 1 > greatest(v_count, case when v_count = 0 then 16 else 0 end) then
        raise exception 'periods % to % are past the bell schedule, which has % periods',
          v_course.start_period, v_course.start_period + v_course.length - 1, v_count using errcode = '22023';
      end if;
      if v_op = 'create' then
        insert into public.courses (id, user_id, name, teacher, room, weekday, start_period, length, first_week, last_week,
                                    odd_even, color, is_highlighted, edited_at)
        values (v_course.id, uid, v_course.name, v_course.teacher, v_course.room, v_course.weekday, v_course.start_period,
                v_course.length, v_course.first_week, v_course.last_week, v_course.odd_even, v_course.color,
                v_course.is_highlighted, now())
        returning * into v_course;
      else
        update public.courses set name = v_course.name, teacher = v_course.teacher, room = v_course.room,
          weekday = v_course.weekday, start_period = v_course.start_period, length = v_course.length,
          first_week = v_course.first_week, last_week = v_course.last_week, odd_even = v_course.odd_even,
          color = v_course.color, is_highlighted = v_course.is_highlighted, edited_at = now()
        where id = v_id returning * into v_course;
      end if;
      select string_agg(o.name, ', ' order by o.start_period) into v_overlap from public.courses o
      where o.user_id = uid and o.deleted_at is null and o.id <> v_course.id and o.weekday = v_course.weekday
        and o.start_period <= v_course.start_period + v_course.length - 1
        and v_course.start_period <= o.start_period + o.length - 1
        and o.first_week <= v_course.last_week and v_course.first_week <= o.last_week
        and not ((o.odd_even = 'odd' and v_course.odd_even = 'even') or (o.odd_even = 'even' and v_course.odd_even = 'odd'));
      if v_overlap is not null then
        v_warnings := v_warnings || format('overlaps %s on the same day and periods', v_overlap);
      end if;
      v_item := public.agent_course_json(v_course);
    end if;
    v_after := to_jsonb(v_course);
    v_summary := v_course.name;

  -- Exams -----------------------------------------------------------------------------------------------
  elsif v_type = 'exam' then
    if v_op = 'create' then
      f := public.agent_fields(operation -> 'fields', array['name', 'course_id', 'day', 'start_time', 'end_time', 'room',
                               'seat', 'note', 'color']);
      if not (f ? 'day' and f ? 'start_time' and f ? 'end_time') or not (f ? 'name' or f ? 'course_id') then
        raise exception 'a new exam needs day, start_time, end_time, and name or course_id' using errcode = '22023';
      end if;
      v_exam.id := gen_random_uuid();
      v_exam.name := '';
      v_exam.room := '';
      v_exam.seat := '';
      v_exam.note := '';
      v_exam.color := 0;
      v_exam.course_id := public.agent_course_id(f, 'course_id', uid);
      if v_exam.course_id is not null then
        -- As in the app: picking a course copies its name, colour and room.
        select c.name, c.color, c.room into v_exam.name, v_exam.color, v_exam.room
        from public.courses c where c.id = v_exam.course_id;
      end if;
    else
      select * into v_exam from public.exams e where e.id = v_id and e.user_id = uid and e.deleted_at is null for update;
      if v_exam.id is null then
        raise exception 'no exam with id %', v_id using errcode = 'P0002';
      end if;
      v_before := to_jsonb(v_exam);
      if v_op = 'update' then
        f := public.agent_fields(operation -> 'fields', array['name', 'course_id', 'day', 'start_time', 'end_time', 'room',
                                 'seat', 'note', 'color']);
        if f = '{}'::jsonb then
          raise exception 'update needs fields' using errcode = '22023';
        end if;
        if f ? 'course_id' then v_exam.course_id := public.agent_course_id(f, 'course_id', uid); end if;
      end if;
    end if;

    if v_op = 'delete' then
      update public.exams set deleted_at = now(), edited_at = now() where id = v_id returning * into v_exam;
      v_item := jsonb_build_object('id', v_exam.id, 'name', v_exam.name, 'deleted', true);
    else
      if f ? 'name' then v_exam.name := public.agent_text(f, 'name', 200); end if;
      if f ? 'day' then v_exam.day := public.agent_date(f, 'day'); end if;
      if f ? 'start_time' then v_exam.start_time := public.agent_time(f, 'start_time'); end if;
      if f ? 'end_time' then v_exam.end_time := public.agent_time(f, 'end_time'); end if;
      if f ? 'room' then v_exam.room := public.agent_text(f, 'room', 200); end if;
      if f ? 'seat' then v_exam.seat := public.agent_text(f, 'seat', 100); end if;
      if f ? 'note' then v_exam.note := public.agent_text(f, 'note', 2000); end if;
      if f ? 'color' then v_exam.color := public.agent_color(f, 'color'); end if;
      if v_exam.name = '' then
        raise exception 'name is 1–200 characters' using errcode = '22023';
      end if;
      if v_exam.day is null or v_exam.start_time is null or v_exam.end_time is null then
        raise exception 'day, start_time and end_time can''t be null' using errcode = '22023';
      end if;
      if v_exam.end_time <= v_exam.start_time then
        raise exception 'end_time (%) is not after start_time (%)', to_char(v_exam.end_time, 'HH24:MI'),
          to_char(v_exam.start_time, 'HH24:MI') using errcode = '22023';
      end if;
      if v_op = 'create' then
        insert into public.exams (id, user_id, name, course_id, color, day, start_time, end_time, room, seat, note, edited_at)
        values (v_exam.id, uid, v_exam.name, v_exam.course_id, v_exam.color, v_exam.day, v_exam.start_time, v_exam.end_time,
                v_exam.room, v_exam.seat, v_exam.note, now())
        returning * into v_exam;
      else
        update public.exams set name = v_exam.name, course_id = v_exam.course_id, color = v_exam.color, day = v_exam.day,
          start_time = v_exam.start_time, end_time = v_exam.end_time, room = v_exam.room, seat = v_exam.seat,
          note = v_exam.note, edited_at = now()
        where id = v_id returning * into v_exam;
      end if;
      select string_agg(o.name, ', ' order by o.start_time) into v_overlap from public.exams o
      where o.user_id = uid and o.deleted_at is null and o.id <> v_exam.id and o.day = v_exam.day
        and o.start_time < v_exam.end_time and v_exam.start_time < o.end_time;
      if v_overlap is not null then
        v_warnings := v_warnings || format('overlaps the exam %s', v_overlap);
      end if;
      v_item := public.agent_exam_json(v_exam);
    end if;
    v_after := to_jsonb(v_exam);
    v_summary := v_exam.name;

  -- To-dos ------------------------------------------------------------------------------------------------
  elsif v_type = 'todo' then
    if v_op = 'create' then
      f := public.agent_fields(operation -> 'fields', array['title', 'notes', 'due_date', 'due_time', 'after_course_id',
                               'is_highlighted']);
      if (select count(*) from public.todos d
          where d.user_id = uid and d.source = 'muse' and d.created_at > now() - interval '1 day') >= 50 then
        raise exception 'too many to-dos from the agent today (50)' using errcode = '54000';
      end if;
      select t.time_zone into v_zone from public.terms t where t.id = uid;
      v_todo.id := gen_random_uuid();
      v_todo.title := '';
      v_todo.notes := '';
      v_todo.due_date := (now() at time zone coalesce(v_zone, 'Asia/Shanghai'))::date;
      v_todo.is_highlighted := false;
    else
      select * into v_todo from public.todos d where d.id = v_id and d.user_id = uid and d.deleted_at is null for update;
      if v_todo.id is null then
        raise exception 'no to-do with id %', v_id using errcode = 'P0002';
      end if;
      v_before := to_jsonb(v_todo);
      if v_op = 'update' then
        f := public.agent_fields(operation -> 'fields', array['title', 'notes', 'due_date', 'due_time', 'after_course_id',
                                 'is_highlighted']);
        if f = '{}'::jsonb then
          raise exception 'update needs fields' using errcode = '22023';
        end if;
      end if;
    end if;

    if v_op = 'delete' then
      update public.todos set deleted_at = now(), edited_at = now() where id = v_id returning * into v_todo;
      v_item := jsonb_build_object('id', v_todo.id, 'title', v_todo.title, 'deleted', true);
    elsif v_op in ('complete', 'reopen') then
      update public.todos
      set completed_at = case when v_op = 'complete' then coalesce(completed_at, date_trunc('second', now())) end,
          edited_at = now()
      where id = v_id returning * into v_todo;
      v_item := public.agent_todo_json(v_todo);
    else
      if f ? 'title' then v_todo.title := public.agent_text(f, 'title', 500); end if;
      if f ? 'notes' then v_todo.notes := public.agent_text(f, 'notes', 2000); end if;
      if f ? 'due_date' then
        v_todo.due_date := public.agent_date(f, 'due_date');
        if v_todo.due_date is null then
          raise exception 'due_date can''t be null' using errcode = '22023';
        end if;
      end if;
      -- A time or a class, not both: setting one clears the other; null for both is "any time".
      if f ? 'due_time' and f ? 'after_course_id' and jsonb_typeof(f -> 'due_time') <> 'null'
         and jsonb_typeof(f -> 'after_course_id') <> 'null' then
        raise exception 'give due_time or after_course_id, not both' using errcode = '22023';
      end if;
      if f ? 'due_time' then
        v_todo.due_time := public.agent_time(f, 'due_time');
        if v_todo.due_time is not null then v_todo.after_course_id := null; end if;
      end if;
      if f ? 'after_course_id' then
        v_todo.after_course_id := public.agent_course_id(f, 'after_course_id', uid);
        if v_todo.after_course_id is not null then v_todo.due_time := null; end if;
      end if;
      if f ? 'is_highlighted' then v_todo.is_highlighted := public.agent_bool(f, 'is_highlighted'); end if;
      if v_todo.title = '' then
        raise exception 'title is 1–500 characters' using errcode = '22023';
      end if;
      if v_op = 'create' then
        insert into public.todos (id, user_id, title, notes, due_date, due_time, after_course_id, is_highlighted, source, edited_at)
        values (v_todo.id, uid, v_todo.title, v_todo.notes, v_todo.due_date, v_todo.due_time, v_todo.after_course_id,
                v_todo.is_highlighted, 'muse', now())
        returning * into v_todo;
      else
        update public.todos set title = v_todo.title, notes = v_todo.notes, due_date = v_todo.due_date,
          due_time = v_todo.due_time, after_course_id = v_todo.after_course_id, is_highlighted = v_todo.is_highlighted,
          edited_at = now()
        where id = v_id returning * into v_todo;
      end if;
      v_item := public.agent_todo_json(v_todo);
    end if;
    v_after := to_jsonb(v_todo);
    v_summary := v_todo.title;

  -- The term -------------------------------------------------------------------------------------------------
  elsif v_type = 'term' then
    f := public.agent_fields(operation -> 'fields', array['start_date', 'weeks']);
    if f = '{}'::jsonb then
      raise exception 'set term needs start_date and/or weeks' using errcode = '22023';
    end if;
    select * into v_term from public.terms t where t.id = uid for update;
    v_before := case when v_term.id is null or v_term.deleted_at is not null then null else to_jsonb(v_term) end;
    if v_term.id is null then
      v_term.weeks := 20;
      v_term.time_zone := 'Asia/Shanghai';
    end if;
    if f ? 'start_date' then
      v_term.start_date := public.agent_date(f, 'start_date');
      if v_term.start_date is null then
        raise exception 'start_date can''t be null' using errcode = '22023';
      end if;
    end if;
    if v_term.start_date is null then
      raise exception 'there is no term yet: give start_date' using errcode = '22023';
    end if;
    -- Week 1 runs Monday–Sunday: the app keeps the Monday.
    v_term.start_date := date_trunc('week', v_term.start_date)::date;
    if f ? 'weeks' then v_term.weeks := public.agent_int(f, 'weeks', 1, 30); end if;
    insert into public.terms (id, user_id, name, start_date, weeks, time_zone, edited_at, deleted_at)
    values (uid, uid, coalesce(v_term.name, ''), v_term.start_date, v_term.weeks, v_term.time_zone, now(), null)
    on conflict (id) do update
      set start_date = excluded.start_date, weeks = excluded.weeks, edited_at = excluded.edited_at, deleted_at = null
    returning * into v_term;
    v_item := jsonb_build_object('start_date', v_term.start_date, 'weeks', v_term.weeks, 'time_zone', v_term.time_zone);
    v_after := to_jsonb(v_term);
    v_id := uid;
    v_summary := format('%s, %s weeks', v_term.start_date, v_term.weeks);

  -- The bell schedule -----------------------------------------------------------------------------------------------
  else
    f := public.agent_fields(operation -> 'fields', array['periods']);
    v_count := (select count(*) from public.period_times p where p.user_id = uid and p.deleted_at is null);
    v_before := case when v_count = 0 then null
                     else jsonb_build_object('periods', public.agent_periods_json(uid)) end;
    v_item := jsonb_build_object('periods', public.agent_set_periods(uid, f -> 'periods'));
    v_after := v_item || jsonb_build_object('edited_at', now());
    v_id := uid;
    v_summary := format('%s periods', jsonb_array_length(v_item -> 'periods'));
  end if;

  -- The trigger drops a write older than the row's edit (a phone whose clock is ahead, or an edit made meanwhile).
  if v_after ->> 'id' is null and v_type <> 'periods' then
    raise exception 'the % was changed on the phone at the same time: read it again and retry', v_type using errcode = '40001';
  end if;

  insert into public.agent_activity (user_id, token_id, token_name, batch_id, op, item_type, item_id, summary, before, after)
  values (uid, token_id, coalesce(token_name, ''), batch, v_op, v_type, coalesce(v_after ->> 'id', v_id::text),
          left(coalesce(v_summary, ''), 200), v_before, v_after);

  return jsonb_build_object('op', v_op, 'type', v_type, 'id', coalesce(v_item ->> 'id', v_id::text), 'item', v_item,
                            'warnings', to_jsonb(v_warnings));
end
$$;
revoke all on function public.agent_apply_one(uuid, text[], uuid, text, uuid, jsonb) from public, anon, authenticated;

-- What the agent-write Edge Function calls: up to 50 operations with the agent's token, all or nothing. With
-- dry_run nothing is kept, but the answer is the same (so the agent can check a plan first). At most 300 changes a
-- day per user. Errors name the operation: "operations[2]: …".
create function public.agent_apply(agent_token text, operations jsonb, dry_run boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  o record;
  n integer;
  i integer;
  batch uuid := gen_random_uuid();
  results jsonb := '[]'::jsonb;
begin
  select * into o from public.agent_token_owner(agent_token);
  if operations is null or jsonb_typeof(operations) <> 'array' or jsonb_array_length(operations) not between 1 and 50 then
    raise exception 'operations is a list of 1–50 operations' using errcode = '22023';
  end if;
  n := jsonb_array_length(operations);
  if (select count(*) from public.agent_activity a where a.user_id = o.owner and a.created_at > now() - interval '1 day') + n > 300 then
    raise exception 'too many changes from the agent today (300)' using errcode = '54000';
  end if;
  delete from public.agent_activity a where a.user_id = o.owner and a.created_at < now() - interval '90 days';

  begin
    for i in 0 .. n - 1 loop
      begin
        results := results || jsonb_build_array(
          public.agent_apply_one(o.owner, o.token_scopes, o.token_id, o.token_name, batch, operations -> i));
      exception when others then
        raise exception 'operations[%]: %', i, sqlerrm using errcode = sqlstate;
      end;
    end loop;
    if dry_run then
      -- Undoes everything above (the results stay: variables aren't rolled back).
      raise exception 'dry run' using errcode = 'CT000';
    end if;
  exception when sqlstate 'CT000' then
    null;
  end;
  return jsonb_build_object('dry_run', coalesce(dry_run, false), 'results', results);
end
$$;
revoke all on function public.agent_apply(text, jsonb, boolean) from public, anon, authenticated;
grant execute on function public.agent_apply(text, jsonb, boolean) to anon, authenticated;

-- 0.8.0's agent-todo: now through agent_apply_one, so it is logged too. Same arguments and answer.
create or replace function public.agent_add_todo(agent_token text, title text, due_date date, due_time time default null,
                                                 notes text default '', after_course_id uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  o record;
begin
  select * into o from public.agent_token_owner(agent_token);
  if after_course_id is not null and due_time is not null then
    raise exception 'give a time or a course, not both' using errcode = '22023';
  end if;
  return public.agent_apply_one(o.owner, o.token_scopes, o.token_id, o.token_name, gen_random_uuid(),
    jsonb_build_object('op', 'create', 'type', 'todo', 'fields', jsonb_strip_nulls(jsonb_build_object(
      'title', agent_add_todo.title, 'notes', coalesce(agent_add_todo.notes, ''), 'due_date', agent_add_todo.due_date,
      'due_time', to_char(agent_add_todo.due_time, 'HH24:MI'), 'after_course_id', agent_add_todo.after_course_id))))
    -> 'item';
end
$$;

-- The snapshot also says which permissions the token has and when it expires (agent-read's view=timetable).
create or replace function public.agent_snapshot(agent_token text, focus_days integer default 7) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  o record;
  uid uuid;
begin
  select * into o from public.agent_token_owner(agent_token);
  uid := o.owner;
  return jsonb_build_object(
    'scopes', to_jsonb(o.token_scopes),
    'token', jsonb_build_object('name', o.token_name,
                                'expires_at', (select t.expires_at from public.agent_tokens t where t.id = o.token_id)),
    'term', (select to_jsonb(t) - 'user_id' - 'edited_at' - 'updated_at' - 'deleted_at'
             from public.terms t where t.user_id = uid and t.deleted_at is null
             order by (t.id = uid) desc, t.edited_at desc limit 1),
    'periods', public.agent_periods_json(uid),
    'courses', coalesce((select jsonb_agg(public.agent_course_json(c) order by c.weekday, c.start_period)
                         from public.courses c where c.user_id = uid and c.deleted_at is null), '[]'),
    'exams', coalesce((select jsonb_agg(public.agent_exam_json(e) order by e.day, e.start_time)
                       from public.exams e
                       where e.user_id = uid and e.deleted_at is null and e.day >= current_date - 30), '[]'),
    'todos', coalesce((select jsonb_agg(public.agent_todo_json(d) order by d.due_date, d.due_time nulls first, d.created_at)
                       from public.todos d
                       where d.user_id = uid and d.deleted_at is null
                         and (d.completed_at is null or d.due_date >= current_date - 30)), '[]'),
    'focus_sessions', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'goal', f.goal,
                                 'started_at', f.started_at, 'ended_at', f.ended_at, 'focus_seconds', f.focus_seconds,
                                 'planned_seconds', f.planned_seconds, 'finished', f.finished)
                               order by f.started_at)
                       from public.focus_sessions f
                       where f.user_id = uid and f.deleted_at is null
                         and f.started_at >= now() - make_interval(days => least(greatest(coalesce(focus_days, 7), 1), 90) + 1)), '[]')
  );
end
$$;

-- ---------------------------------------------------------------------------------------------
-- Undo (the app's activity list): puts the row back as it was before the agent's change, unless it has been
-- changed since. Raises CT001 "changed since" or CT002 "already undone".

create function public.undo_agent_activity(activity_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  a public.agent_activity;
  stamp timestamptz;
  current_stamp timestamptz;
begin
  if uid is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  select * into a from public.agent_activity x where x.id = activity_id and x.user_id = uid for update;
  if a.id is null then
    raise exception 'no such change' using errcode = 'P0002';
  end if;
  if a.undone_at is not null then
    raise exception 'already undone' using errcode = 'CT002';
  end if;
  stamp := (a.after ->> 'edited_at')::timestamptz;

  current_stamp := case a.item_type
    when 'course' then (select c.edited_at from public.courses c where c.id = a.item_id::uuid and c.user_id = uid)
    when 'exam' then (select e.edited_at from public.exams e where e.id = a.item_id::uuid and e.user_id = uid)
    when 'todo' then (select d.edited_at from public.todos d where d.id = a.item_id::uuid and d.user_id = uid)
    when 'term' then (select t.edited_at from public.terms t where t.id = uid)
    else (select max(p.edited_at) from public.period_times p where p.user_id = uid)
  end;
  if current_stamp is distinct from stamp then
    raise exception 'changed since' using errcode = 'CT001';
  end if;

  if a.item_type = 'periods' then
    if a.before is null then
      update public.period_times set deleted_at = now(), edited_at = now() where user_id = uid and deleted_at is null;
    else
      perform public.agent_set_periods(uid, a.before -> 'periods');
    end if;
  elsif a.before is null then
    -- Made by the agent: delete it.
    case a.item_type
      when 'course' then update public.courses set deleted_at = now(), edited_at = now() where id = a.item_id::uuid;
      when 'exam' then update public.exams set deleted_at = now(), edited_at = now() where id = a.item_id::uuid;
      when 'todo' then update public.todos set deleted_at = now(), edited_at = now() where id = a.item_id::uuid;
      else update public.terms set deleted_at = now(), edited_at = now() where id = uid;
    end case;
  else
    case a.item_type
      when 'course' then
        update public.courses c set (name, teacher, room, weekday, start_period, length, first_week, last_week, odd_even,
                                     color, is_highlighted, deleted_at, edited_at)
          = (select r.name, r.teacher, r.room, r.weekday, r.start_period, r.length, r.first_week, r.last_week, r.odd_even,
                    r.color, r.is_highlighted, r.deleted_at, now()
             from jsonb_populate_record(null::public.courses, a.before - 'week_range') r)
        where c.id = a.item_id::uuid;
      when 'exam' then
        update public.exams e set (name, course_id, color, day, start_time, end_time, room, seat, note, deleted_at, edited_at)
          = (select r.name, r.course_id, r.color, r.day, r.start_time, r.end_time, r.room, r.seat, r.note, r.deleted_at, now()
             from jsonb_populate_record(null::public.exams, a.before) r)
        where e.id = a.item_id::uuid;
      when 'todo' then
        update public.todos d set (title, notes, due_date, due_time, after_course_id, completed_at, is_highlighted,
                                   deleted_at, edited_at)
          = (select r.title, r.notes, r.due_date, r.due_time, r.after_course_id, r.completed_at, r.is_highlighted,
                    r.deleted_at, now()
             from jsonb_populate_record(null::public.todos, a.before) r)
        where d.id = a.item_id::uuid;
      else
        update public.terms t set (start_date, weeks, deleted_at, edited_at)
          = (select r.start_date, r.weeks, r.deleted_at, now() from jsonb_populate_record(null::public.terms, a.before) r)
        where t.id = uid;
    end case;
  end if;

  update public.agent_activity set undone_at = now() where id = a.id;
  return jsonb_build_object('id', a.id, 'undone', true);
end
$$;

revoke all on function public.create_agent_token(text, text[], integer) from public, anon, authenticated;
revoke all on function public.update_agent_token(uuid, text[]) from public, anon, authenticated;
revoke all on function public.agent_token_owner(text) from public, anon, authenticated;
revoke all on function public.undo_agent_activity(uuid) from public, anon, authenticated;
grant execute on function public.create_agent_token(text, text[], integer) to authenticated;
grant execute on function public.update_agent_token(uuid, text[]) to authenticated;
grant execute on function public.undo_agent_activity(uuid) to authenticated;
