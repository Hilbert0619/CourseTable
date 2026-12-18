-- Timetable and planner sync and the agent tokens (20261217100000_planner_sync.sql): row-level security, the
-- newest edit winning, the server's pull cursor, and what an agent token can and can't do.
begin;
select plan(36);

insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'a@example.test'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'b@example.test');

-- Tokens handed between the roles below.
create temp table tokens (owner text, scopes text, token text);
grant all on tokens to anon, authenticated;

-- Schema ------------------------------------------------------------------------------------------
select has_table('public', 'terms', 'terms exists');
select has_table('public', 'period_times', 'period_times exists');
select has_table('public', 'courses', 'courses exists');
select has_table('public', 'exams', 'exams exists');
select has_table('public', 'todos', 'todos exists');
select has_table('public', 'focus_sessions', 'focus_sessions exists');
select has_table('public', 'agent_tokens', 'agent_tokens exists');
select ok(
  (select bool_and(relrowsecurity) from pg_class
   where oid in ('public.terms'::regclass, 'public.period_times'::regclass, 'public.courses'::regclass, 'public.exams'::regclass,
                 'public.todos'::regclass, 'public.focus_sessions'::regclass, 'public.agent_tokens'::regclass)),
  'row-level security is on for every new table');
select table_privs_are('public', 'courses', 'anon', array[]::text[], 'anon: no access to courses');
select table_privs_are('public', 'courses', 'authenticated', array['INSERT', 'SELECT', 'UPDATE'],
  'signed-in users read, add and edit courses, never delete them');
select ok(not has_column_privilege('authenticated', 'public.agent_tokens', 'token_hash', 'select'),
  'nobody reads token hashes through the API');

-- Learner A ----------------------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims to '{"sub": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", "role": "authenticated"}';

select lives_ok($$
  insert into public.terms (id, start_date, weeks, time_zone, edited_at)
  values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', '2026-09-07', 18, 'Asia/Shanghai', '2026-12-17 08:00+08');
  insert into public.period_times (period_index, start_time, end_time, edited_at)
  values (1, '08:00', '08:45', '2026-12-17 08:00+08'), (2, '08:55', '09:40', '2026-12-17 08:00+08');
  insert into public.courses (id, name, room, weekday, start_period, length, first_week, last_week, odd_even, edited_at, updated_at)
  values ('c0000000-0000-4000-8000-000000000001', 'Calculus', 'A101', 4, 1, 2, 1, 16, 'all', '2026-12-17 08:00+08', '2000-01-01+00');
$$, 'a learner uploads a term, periods and a course');
select ok((select updated_at > '2026-01-01' from public.courses where id = 'c0000000-0000-4000-8000-000000000001'),
  'the server stamps updated_at, whatever the device sent');
select is((select week_range from public.courses where id = 'c0000000-0000-4000-8000-000000000001'), '1-16',
  'week_range reads like "1-16"');

update public.courses set room = 'OLD', edited_at = '2026-12-17 07:00+08' where id = 'c0000000-0000-4000-8000-000000000001';
select is((select room from public.courses where id = 'c0000000-0000-4000-8000-000000000001'), 'A101',
  'an older edit from another device is dropped');
update public.courses set room = 'B202', edited_at = '2026-12-17 09:00+08' where id = 'c0000000-0000-4000-8000-000000000001';
select is((select room from public.courses where id = 'c0000000-0000-4000-8000-000000000001'), 'B202', 'a newer edit is kept');

select lives_ok($$
  insert into public.courses (id, name, weekday, start_period, length, first_week, last_week, edited_at)
  values ('c0000000-0000-4000-8000-000000000001', 'Calculus', 4, 1, 2, 1, 16, '2026-12-17 10:00+08')
  on conflict (id) do update set deleted_at = '2026-12-17 10:00+08', edited_at = excluded.edited_at;
  insert into public.courses (id, name, weekday, start_period, length, first_week, last_week, edited_at)
  values ('c0000000-0000-4000-8000-000000000002', 'Physics', 5, 1, 2, 1, 16, '2026-12-17 08:00+08');
$$, 'an upsert marks a course deleted');
select throws_ok('delete from public.courses', '42501', null, 'rows are never deleted through the API');
select throws_ok($$
  insert into public.todos (id, user_id, title, due_date, edited_at)
  values (gen_random_uuid(), 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'x', '2026-12-17', now())
$$, '42501', null, 'nobody writes rows for someone else');

insert into tokens select 'a', 'read', token from public.create_agent_token('Muse');
insert into tokens select 'a', 'write', token from public.create_agent_token('Muse writer', array['todo:write']);
select ok((select bool_and(token like 'ctk\_%' and length(token) > 40) from tokens), 'tokens start with ctk_ and are long');
select is((select array_agg(scopes::text order by name) from public.agent_tokens), array['{read}', '{read,todo:write}'],
  'a learner sees their tokens and their scopes');
select throws_ok('select token_hash from public.agent_tokens', '42501', null, 'not the hashes');
select throws_ok($$ insert into public.agent_tokens (name, token_hash, prefix) values ('x', '\x00', 'x') $$, '42501', null,
  'tokens are made only by create_agent_token');

-- Learner B ----------------------------------------------------------------------------------------
set local request.jwt.claims to '{"sub": "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb", "role": "authenticated"}';
select is((select count(*)::int from public.courses), 0, 'another learner sees none of the courses');
select is((select count(*)::int from public.agent_tokens), 0, 'or the tokens');
insert into tokens select 'b', 'read', token from public.create_agent_token('B agent');

-- The agent (no account, only its token) ------------------------------------------------------------
reset role;
set local role anon;
set local request.jwt.claims to '{"role": "anon"}';

select throws_ok('select count(*) from public.courses', '42501', null, 'anonymous clients cannot read courses');
select throws_ok($$ select public.create_agent_token('x') $$, '42501', null, 'anonymous clients cannot make tokens');
select is((select jsonb_array_length(public.agent_snapshot((select token from tokens where owner = 'a' and scopes = 'read'))->'courses')), 1,
  'a token reads its owner''s courses, without the deleted one');
select is((select public.agent_snapshot((select token from tokens where owner = 'a' and scopes = 'read'))->'term'->>'time_zone'), 'Asia/Shanghai',
  'and the term with its time zone');
select is((select jsonb_array_length(public.agent_snapshot((select token from tokens where owner = 'b'))->'courses')), 0,
  'another learner''s token reads none of them');
select throws_ok($$ select public.agent_snapshot('ctk_not-a-token') $$, '28000', null, 'a wrong token is refused');
select throws_ok($$ select public.agent_add_todo((select token from tokens where owner = 'a' and scopes = 'read'), 'x', '2026-12-18') $$,
  '42501', null, 'a read-only token cannot add to-dos');
select is((select public.agent_add_todo((select token from tokens where owner = 'a' and scopes = 'write'), 'Hand in essay', '2026-12-18', '15:00')->>'source'),
  'muse', 'a token with todo:write adds a to-do marked muse');

-- A revokes the read-only token -------------------------------------------------------------------------
reset role;
set local role authenticated;
set local request.jwt.claims to '{"sub": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", "role": "authenticated"}';
select is((select title || ' ' || to_char(due_time, 'HH24:MI') from public.todos where source = 'muse'), 'Hand in essay 15:00',
  'the agent''s to-do syncs to its owner');
select lives_ok($$ select public.revoke_agent_token((select id from public.agent_tokens where name = 'Muse')) $$, 'a learner revokes a token');

reset role;
set local role anon;
set local request.jwt.claims to '{"role": "anon"}';
select throws_ok($$ select public.agent_snapshot((select token from tokens where owner = 'a' and scopes = 'read')) $$, '28000', null,
  'a revoked token is refused');

reset role;
select * from finish();
rollback;
