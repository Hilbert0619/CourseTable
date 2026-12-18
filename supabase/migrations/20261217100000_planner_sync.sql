-- Timetable and planner sync (0.8.0, docs/agent-api.md and docs/design-0.8.md): the term, the bell schedule,
-- courses, exams, to-dos and focus sessions of each signed-in user, plus read-only (optionally to-do-writing)
-- tokens for the user's own agent (Muse).
--
-- Every synced table has:
--   user_id     the owner (auth.uid() by default); row-level security limits every client to its own rows
--   edited_at   when the device made the edit (its clock): newest edit wins, an older one is dropped
--   updated_at  stamped by the server on every write: the pull cursor (rows with updated_at > cursor)
--   deleted_at  soft delete, so a delete reaches other devices and isn't brought back by a late upload
-- Nothing is deleted through the API.

-- ---------------------------------------------------------------------------------------------
-- Tables.

-- The term. The app keeps one, whose id is the user's id.
create table public.terms (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  name text not null default '' check (char_length(name) <= 100),
  start_date date not null,
  weeks integer not null check (weeks between 1 and 30),
  time_zone text not null default 'Asia/Shanghai' check (char_length(time_zone) between 1 and 64),
  edited_at timestamptz not null,
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);
comment on column public.terms.start_date is 'Monday of teaching week 1.';
comment on column public.terms.time_zone is 'The phone''s time zone (IANA name): what "today" and "now" mean for this user.';
create index terms_user_updated_idx on public.terms (user_id, updated_at);

-- The bell schedule: period 1, 2, … of every day.
create table public.period_times (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  period_index integer not null check (period_index between 1 and 16),
  start_time time not null,
  end_time time not null,
  edited_at timestamptz not null,
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (user_id, period_index)
);
create index period_times_user_updated_idx on public.period_times (user_id, updated_at);

create table public.courses (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  name text not null check (char_length(name) <= 200),
  teacher text not null default '' check (char_length(teacher) <= 200),
  room text not null default '' check (char_length(room) <= 200),
  weekday smallint not null check (weekday between 1 and 7),
  start_period smallint not null check (start_period between 1 and 16),
  length smallint not null check (length between 1 and 16),
  first_week smallint not null check (first_week between 1 and 60),
  last_week smallint not null check (last_week between 1 and 60),
  week_range text generated always as (first_week::text || '-' || last_week::text) stored,
  odd_even text not null default 'all' check (odd_even in ('all', 'odd', 'even')),
  color smallint not null default 0 check (color between 0 and 99),
  is_highlighted boolean not null default false,
  edited_at timestamptz not null,
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);
comment on column public.courses.weekday is 'Monday = 1 … Sunday = 7.';
comment on column public.courses.length is 'Number of consecutive periods from start_period.';
create index courses_user_updated_idx on public.courses (user_id, updated_at);

create table public.exams (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  name text not null check (char_length(name) <= 200),
  course_id uuid,
  color smallint not null default 0 check (color between 0 and 99),
  day date not null,
  start_time time not null,
  end_time time not null,
  room text not null default '' check (char_length(room) <= 200),
  seat text not null default '' check (char_length(seat) <= 100),
  note text not null default '' check (char_length(note) <= 2000),
  edited_at timestamptz not null,
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);
create index exams_user_updated_idx on public.exams (user_id, updated_at);

create table public.todos (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  title text not null check (char_length(title) between 1 and 500),
  notes text not null default '' check (char_length(notes) <= 2000),
  due_date date not null,
  due_time time,
  after_course_id uuid,
  completed_at timestamptz,
  is_highlighted boolean not null default false,
  source text not null default 'app' check (source in ('app', 'muse')),
  created_at timestamptz not null default now(),
  edited_at timestamptz not null,
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  check (due_time is null or after_course_id is null)
);
comment on column public.todos.due_time is 'A time of due_date; null for "anytime" and for after-class to-dos.';
comment on column public.todos.after_course_id is 'Due when this course''s class on due_date ends.';
comment on column public.todos.source is 'app, or muse for a to-do the agent created (agent-todo).';
create index todos_user_updated_idx on public.todos (user_id, updated_at);

create table public.focus_sessions (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  goal text not null default '' check (char_length(goal) <= 500),
  started_at timestamptz not null,
  ended_at timestamptz not null,
  focus_seconds integer not null check (focus_seconds between 0 and 86400),
  planned_seconds integer not null default 0 check (planned_seconds between 0 and 86400),
  finished boolean not null default false,
  edited_at timestamptz not null,
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);
create index focus_sessions_user_updated_idx on public.focus_sessions (user_id, updated_at);
create index focus_sessions_user_started_idx on public.focus_sessions (user_id, started_at);

-- Tokens for the user's agent. Only a SHA-256 hash is stored; the token itself is shown once in the app.
create table public.agent_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 60),
  token_hash bytea not null unique,
  prefix text not null,
  scopes text[] not null default '{read}' check (scopes <@ array['read', 'todo:write']::text[] and 'read' = any (scopes)),
  created_at timestamptz not null default now(),
  last_used_at timestamptz,
  revoked_at timestamptz
);
comment on column public.agent_tokens.prefix is 'The first characters of the token, to tell tokens apart in the app.';
create index agent_tokens_user_idx on public.agent_tokens (user_id);

-- ---------------------------------------------------------------------------------------------
-- Triggers: the server's clock for the pull cursor, and the newest edit wins.

create function public.stamp_synced_row() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and new.edited_at < old.edited_at then
    return null;
  end if;
  new.updated_at := now();
  return new;
end
$$;
revoke all on function public.stamp_synced_row() from public, anon, authenticated;

create trigger terms_stamp before insert or update on public.terms
  for each row execute function public.stamp_synced_row();
create trigger period_times_stamp before insert or update on public.period_times
  for each row execute function public.stamp_synced_row();
create trigger courses_stamp before insert or update on public.courses
  for each row execute function public.stamp_synced_row();
create trigger exams_stamp before insert or update on public.exams
  for each row execute function public.stamp_synced_row();
create trigger todos_stamp before insert or update on public.todos
  for each row execute function public.stamp_synced_row();
create trigger focus_sessions_stamp before insert or update on public.focus_sessions
  for each row execute function public.stamp_synced_row();

-- ---------------------------------------------------------------------------------------------
-- Row-level security: each user reads and writes only their own rows.

alter table public.terms enable row level security;
alter table public.period_times enable row level security;
alter table public.courses enable row level security;
alter table public.exams enable row level security;
alter table public.todos enable row level security;
alter table public.focus_sessions enable row level security;
alter table public.agent_tokens enable row level security;

create policy "Read your own terms" on public.terms for select to authenticated using (user_id = (select auth.uid()));
create policy "Add your own terms" on public.terms for insert to authenticated with check (user_id = (select auth.uid()));
create policy "Edit your own terms" on public.terms for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create policy "Read your own periods" on public.period_times for select to authenticated using (user_id = (select auth.uid()));
create policy "Add your own periods" on public.period_times for insert to authenticated with check (user_id = (select auth.uid()));
create policy "Edit your own periods" on public.period_times for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create policy "Read your own courses" on public.courses for select to authenticated using (user_id = (select auth.uid()));
create policy "Add your own courses" on public.courses for insert to authenticated with check (user_id = (select auth.uid()));
create policy "Edit your own courses" on public.courses for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create policy "Read your own exams" on public.exams for select to authenticated using (user_id = (select auth.uid()));
create policy "Add your own exams" on public.exams for insert to authenticated with check (user_id = (select auth.uid()));
create policy "Edit your own exams" on public.exams for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create policy "Read your own to-dos" on public.todos for select to authenticated using (user_id = (select auth.uid()));
create policy "Add your own to-dos" on public.todos for insert to authenticated with check (user_id = (select auth.uid()));
create policy "Edit your own to-dos" on public.todos for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create policy "Read your own focus sessions" on public.focus_sessions for select to authenticated using (user_id = (select auth.uid()));
create policy "Add your own focus sessions" on public.focus_sessions for insert to authenticated with check (user_id = (select auth.uid()));
create policy "Edit your own focus sessions" on public.focus_sessions for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create policy "Read your own agent tokens" on public.agent_tokens for select to authenticated using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------------------------
-- Privileges. Anonymous clients get none of the tables; tokens are created and revoked only through the
-- functions below, and the hash is never readable.

revoke all on public.terms, public.period_times, public.courses, public.exams, public.todos, public.focus_sessions,
  public.agent_tokens from anon, authenticated;
grant select, insert, update on public.terms, public.period_times, public.courses, public.exams, public.todos,
  public.focus_sessions to authenticated;
grant select (id, name, prefix, scopes, created_at, last_used_at, revoked_at) on public.agent_tokens to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Agent tokens.

-- A new token for the signed-in user: returned once, stored as a hash. At most 10 tokens in use at a time.
create function public.create_agent_token(token_name text, token_scopes text[] default '{read}')
returns table (id uuid, token text, prefix text, scopes text[])
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  new_token text;
  new_scopes text[];
  new_id uuid;
begin
  if uid is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if (select count(*) from public.agent_tokens t where t.user_id = uid and t.revoked_at is null) >= 10 then
    raise exception 'too many tokens: revoke one first' using errcode = '54000';
  end if;
  new_scopes := array(select distinct s from unnest(array['read'] || coalesce(token_scopes, '{}')) s order by 1);
  new_token := 'ctk_' || rtrim(translate(encode(extensions.gen_random_bytes(32), 'base64'), '+/', '-_'), '=');
  insert into public.agent_tokens (user_id, name, token_hash, prefix, scopes)
  values (uid, btrim(token_name), sha256(convert_to(new_token, 'UTF8')), left(new_token, 10), new_scopes)
  returning agent_tokens.id into new_id;
  return query select new_id, new_token, left(new_token, 10), new_scopes;
end
$$;

create function public.revoke_agent_token(token_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  update public.agent_tokens set revoked_at = now()
  where id = token_id and user_id = auth.uid() and revoked_at is null;
end
$$;

-- The owner of a token that is in use, and its scopes; marks it used (at most once a minute).
create function public.agent_token_owner(agent_token text, out owner uuid, out token_scopes text[])
language plpgsql security definer set search_path = '' as $$
declare
  token_id uuid;
begin
  select t.id, t.user_id, t.scopes into token_id, owner, token_scopes
  from public.agent_tokens t
  where t.token_hash = sha256(convert_to(coalesce(agent_token, ''), 'UTF8')) and t.revoked_at is null;
  if owner is null then
    raise exception 'invalid agent token' using errcode = '28000';
  end if;
  update public.agent_tokens set last_used_at = now()
  where id = token_id and (last_used_at is null or last_used_at < now() - interval '1 minute');
end
$$;

-- Everything the agent views are worked out from (supabase/functions/_shared/agenda.ts): the term, the bell
-- schedule, courses, exams from 30 days back, to-dos not done or due in the last 30 days, and focus sessions of
-- the last `focus_days` days (at most 90). Deleted rows are left out.
create function public.agent_snapshot(agent_token text, focus_days integer default 7) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid;
  scopes text[];
begin
  select o.owner, o.token_scopes into uid, scopes from public.agent_token_owner(agent_token) o;
  return jsonb_build_object(
    'scopes', to_jsonb(scopes),
    'term', (select to_jsonb(t) - 'user_id' - 'edited_at' - 'updated_at' - 'deleted_at'
             from public.terms t where t.user_id = uid and t.deleted_at is null
             order by (t.id = uid) desc, t.edited_at desc limit 1),
    'periods', coalesce((select jsonb_agg(jsonb_build_object('period_index', p.period_index,
                                 'start_time', to_char(p.start_time, 'HH24:MI'), 'end_time', to_char(p.end_time, 'HH24:MI'))
                               order by p.period_index)
                         from public.period_times p where p.user_id = uid and p.deleted_at is null), '[]'),
    'courses', coalesce((select jsonb_agg(to_jsonb(c) - 'user_id' - 'edited_at' - 'updated_at' - 'deleted_at'
                                          order by c.weekday, c.start_period)
                         from public.courses c where c.user_id = uid and c.deleted_at is null), '[]'),
    'exams', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'course_id', e.course_id,
                                 'day', e.day, 'start_time', to_char(e.start_time, 'HH24:MI'),
                                 'end_time', to_char(e.end_time, 'HH24:MI'), 'room', e.room, 'seat', e.seat, 'note', e.note)
                               order by e.day, e.start_time)
                       from public.exams e
                       where e.user_id = uid and e.deleted_at is null and e.day >= current_date - 30), '[]'),
    'todos', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'title', d.title, 'notes', d.notes,
                                 'due_date', d.due_date, 'due_time', to_char(d.due_time, 'HH24:MI'),
                                 'after_course_id', d.after_course_id, 'completed_at', d.completed_at,
                                 'is_highlighted', d.is_highlighted, 'source', d.source, 'created_at', d.created_at)
                               order by d.due_date, d.due_time nulls first, d.created_at)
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

-- A to-do from the agent (a token with the todo:write scope), marked source = 'muse'. At most 50 a day per user.
create function public.agent_add_todo(agent_token text, title text, due_date date, due_time time default null,
                                      notes text default '', after_course_id uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid;
  scopes text[];
  created public.todos;
begin
  select o.owner, o.token_scopes into uid, scopes from public.agent_token_owner(agent_token) o;
  if not ('todo:write' = any (scopes)) then
    raise exception 'this token cannot create to-dos' using errcode = '42501';
  end if;
  if (select count(*) from public.todos d where d.user_id = uid and d.source = 'muse' and d.created_at > now() - interval '1 day') >= 50 then
    raise exception 'too many to-dos from the agent today' using errcode = '54000';
  end if;
  if after_course_id is not null and due_time is not null then
    raise exception 'give a time or a course, not both' using errcode = '22023';
  end if;
  insert into public.todos (id, user_id, title, notes, due_date, due_time, after_course_id, source, edited_at)
  values (gen_random_uuid(), uid, btrim(agent_add_todo.title), coalesce(agent_add_todo.notes, ''), agent_add_todo.due_date,
          agent_add_todo.due_time, agent_add_todo.after_course_id, 'muse', now())
  returning * into created;
  return jsonb_build_object('id', created.id, 'title', created.title, 'notes', created.notes, 'due_date', created.due_date,
                            'due_time', to_char(created.due_time, 'HH24:MI'), 'after_course_id', created.after_course_id,
                            'source', created.source, 'created_at', created.created_at);
end
$$;

revoke all on function public.create_agent_token(text, text[]) from public, anon, authenticated;
revoke all on function public.revoke_agent_token(uuid) from public, anon, authenticated;
revoke all on function public.agent_token_owner(text) from public, anon, authenticated;
revoke all on function public.agent_snapshot(text, integer) from public, anon, authenticated;
revoke all on function public.agent_add_todo(text, text, date, time, text, uuid) from public, anon, authenticated;
grant execute on function public.create_agent_token(text, text[]) to authenticated;
grant execute on function public.revoke_agent_token(uuid) to authenticated;
-- The agent functions take the token itself, so they need no account: the Edge Functions call them with the
-- publishable key.
grant execute on function public.agent_snapshot(text, integer) to anon, authenticated;
grant execute on function public.agent_add_todo(text, text, date, time, text, uuid) to anon, authenticated;
