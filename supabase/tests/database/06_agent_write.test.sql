-- The agent's writes (20261218100000_agent_write.sql): permissions per token, checks on every field, all-or-nothing
-- batches and dry runs, the term and the bell schedule, expiry, the activity log and undo.
begin;
select plan(49);

insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'a@example.test'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'b@example.test');

create temp table tokens (name text, token text);
create temp table made (name text, result jsonb);
grant all on tokens, made to anon, authenticated;

-- Learner A: a term, four periods, Calculus (Thu 1–2, colour 0), a to-do, and tokens ----------------------------------
set local role authenticated;
set local request.jwt.claims to '{"sub": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", "role": "authenticated"}';

insert into public.terms (id, start_date, weeks, time_zone, edited_at)
values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', '2026-09-07', 18, 'Asia/Shanghai', '2026-12-17 08:00+08');
insert into public.period_times (period_index, start_time, end_time, edited_at)
values (1, '08:00', '08:45', '2026-12-17 08:00+08'), (2, '08:55', '09:40', '2026-12-17 08:00+08'),
       (3, '10:00', '10:45', '2026-12-17 08:00+08'), (4, '10:55', '11:40', '2026-12-17 08:00+08');
insert into public.courses (id, name, room, weekday, start_period, length, first_week, last_week, color, edited_at)
values ('c1000000-0000-4000-8000-000000000001', 'Calculus', 'A101', 4, 1, 2, 1, 16, 0, '2026-12-17 08:00+08');
insert into public.todos (id, title, due_date, edited_at)
values ('d1000000-0000-4000-8000-000000000001', 'Read chapter 3', '2026-12-17', '2026-12-17 08:00+08');

insert into tokens select 'read', token from public.create_agent_token('Reader');
insert into tokens select 'todo', token from public.create_agent_token('Adder', array['todo:write']);
insert into tokens select 'edit', token from public.create_agent_token('Editor', array['todo:edit']);
insert into tokens select 'all', token
  from public.create_agent_token('Muse', array['todo:write', 'todo:edit', 'timetable:write', 'exam:write', 'delete'], 30);
insert into tokens select 'expired', token from public.create_agent_token('Old', array['timetable:write'], 1);

select is((select expires_at::date - current_date from public.agent_tokens where name = 'Muse'), 30, 'a token can expire in 30 days');
select throws_ok($$ select public.create_agent_token('x', array['root']) $$, '22023', null, 'unknown permissions are refused');
select is((select public.update_agent_token((select id from public.agent_tokens where name = 'Adder'), array['todo:write', 'todo:edit'])),
  array['read', 'todo:edit', 'todo:write'], 'the owner changes a token''s permissions');

set local request.jwt.claims to '{"sub": "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb", "role": "authenticated"}';
insert into tokens select 'b', token
  from public.create_agent_token('B', array['todo:write', 'todo:edit', 'timetable:write', 'exam:write', 'delete']);
select throws_ok($$ select public.update_agent_token((select id from public.agent_tokens where name = 'Muse'), '{read}') $$,
  'P0002', null, 'not another learner''s tokens');

reset role;
update public.agent_tokens set expires_at = now() - interval '1 minute' where name = 'Old';
set local role anon;
set local request.jwt.claims to '{"role": "anon"}';

-- Permissions ------------------------------------------------------------------------------------------------------------
select throws_ok($$ select public.agent_apply((select token from tokens where name = 'read'),
  '[{"op": "create", "type": "course", "fields": {"name": "X", "weekday": 1, "start_period": 1}}]') $$,
  '42501', null, 'a read-only token changes nothing');
select throws_ok($$ select public.agent_apply((select token from tokens where name = 'edit'),
  '[{"op": "delete", "type": "todo", "id": "d1000000-0000-4000-8000-000000000001"}]') $$,
  '42501', null, 'deleting needs the delete permission');
select throws_ok($$ select public.agent_apply((select token from tokens where name = 'expired'), '[{"op": "set", "type": "term", "fields": {"weeks": 20}}]') $$,
  '28000', null, 'an expired token is refused');
select isnt((select public.agent_apply((select token from tokens where name = 'edit'),
  '[{"op": "complete", "type": "todo", "id": "d1000000-0000-4000-8000-000000000001"}]') -> 'results' -> 0 -> 'item' ->> 'completed_at'),
  null, 'todo:edit completes a to-do the user made');
select throws_ok($$ select public.agent_apply((select token from tokens where name = 'todo'),
  '{"op": "create", "type": "todo", "fields": {"title": "Ask about the exam room"}}') $$,
  '22023', null, 'operations is a list (agent-write wraps a single one)');

-- Courses ---------------------------------------------------------------------------------------------------------------
insert into made select 'physics', public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "create", "type": "course", "fields": {"name": "Physics", "room": "B2", "weekday": 5, "start_period": 3}}]');
select is((select r -> 'item' ->> 'name' || ' ' || (r -> 'item' ->> 'length') || ' ' || (r -> 'item' ->> 'last_week') || ' ' ||
                  (r -> 'item' ->> 'color') || ' ' || (r -> 'item' ->> 'week_range')
           from (select result -> 'results' -> 0 as r from made where name = 'physics') x),
  'Physics 2 18 1 1-18', 'a new course: 2 periods, every week of the term, the least used colour');
select throws_like($$ select public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "create", "type": "course", "fields": {"name": "Late", "weekday": 2, "start_period": 4}}]') $$,
  '%past the bell schedule, which has 4 periods%', 'periods past the bell schedule are refused');
select throws_like($$ select public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "create", "type": "course", "fields": {"name": "Odd", "weekday": 2, "start_period": 1, "first_week": 9, "last_week": 3}}]') $$,
  '%first_week (9) is after last_week (3)%', 'week ranges are checked');
select throws_like($$ select public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "create", "type": "course", "fields": {"name": "X", "weekday": 2, "start_period": 1, "teachr": "Li"}}]') $$,
  'operations[0]: unknown field teachr%', 'misspelt fields are refused, and the error names the operation');
insert into made select 'overlap', public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "create", "type": "course", "fields": {"name": "Seminar", "weekday": 4, "start_period": 2, "length": 1, "color": "teal"}}]');
select is((select result -> 'results' -> 0 -> 'warnings' ->> 0 from made where name = 'overlap'),
  'overlaps Calculus on the same day and periods', 'an overlapping class is added with a warning');
select is((select result -> 'results' -> 0 -> 'item' ->> 'color' from made where name = 'overlap'), '4', 'colours by name');
select is((select public.agent_apply((select token from tokens where name = 'all'),
  jsonb_build_array(jsonb_build_object('op', 'update', 'type', 'course', 'id', (select result -> 'results' -> 0 ->> 'id' from made where name = 'physics'),
                                       'fields', jsonb_build_object('room', 'B305', 'odd_even', 'odd'))))
  -> 'results' -> 0 -> 'item' ->> 'room'), 'B305', 'the agent edits a course');
select throws_ok($$ select public.agent_apply((select token from tokens where name = 'b'),
  '[{"op": "update", "type": "course", "id": "c1000000-0000-4000-8000-000000000001", "fields": {"room": "Z"}}]') $$,
  'P0002', null, 'another learner''s token can''t find A''s course');

-- Exams --------------------------------------------------------------------------------------------------------------
insert into made select 'exam', public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "create", "type": "exam", "fields": {"course_id": "c1000000-0000-4000-8000-000000000001", "day": "2027-01-08", "start_time": "09:00", "end_time": "11:00", "seat": "17"}}]');
select is((select r ->> 'name' || ' ' || (r ->> 'room') || ' ' || (r ->> 'color') || ' ' || (r ->> 'start_time') || ' ' || (r ->> 'seat')
           from (select result -> 'results' -> 0 -> 'item' as r from made where name = 'exam') x),
  'Calculus A101 0 09:00 17', 'an exam picked from a course takes its name, room and colour');
select throws_like($$ select public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "create", "type": "exam", "fields": {"name": "X", "day": "2027-01-09", "start_time": "11:00", "end_time": "10:00"}}]') $$,
  '%end_time (10:00) is not after start_time (11:00)%', 'an exam ends after it starts');
select throws_like($$ select public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "create", "type": "exam", "fields": {"name": "X", "day": "2027-02-30", "start_time": "09:00", "end_time": "10:00"}}]') $$,
  '%day is not a real date%', 'dates are checked');

-- To-dos ------------------------------------------------------------------------------------------------------------
insert into made select 'todo', public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "create", "type": "todo", "fields": {"title": "Bring ID card", "due_date": "2027-01-08", "after_course_id": "c1000000-0000-4000-8000-000000000001"}}]');
select is((select result -> 'results' -> 0 -> 'item' ->> 'source' from made where name = 'todo'), 'muse', 'the agent''s to-dos are marked muse');
select is((select public.agent_apply((select token from tokens where name = 'all'),
  jsonb_build_array(jsonb_build_object('op', 'update', 'type', 'todo', 'id', (select result -> 'results' -> 0 ->> 'id' from made where name = 'todo'),
                                       'fields', jsonb_build_object('due_time', '08:30'))))
  -> 'results' -> 0 -> 'item' ->> 'after_course_id'), null, 'giving a time clears the class');
select is((select public.agent_add_todo((select token from tokens where name = 'todo'), 'Old style', '2026-12-18', '15:00') ->> 'source'),
  'muse', '0.8.0''s agent_add_todo still works');

-- Deleting, batches, dry runs --------------------------------------------------------------------------------------------
select is((select public.agent_apply((select token from tokens where name = 'all'),
  jsonb_build_array(jsonb_build_object('op', 'delete', 'type', 'exam', 'id', (select result -> 'results' -> 0 ->> 'id' from made where name = 'exam'))))
  -> 'results' -> 0 -> 'item' ->> 'deleted'), 'true', 'a token with delete deletes an exam');
select throws_like($$ select public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "create", "type": "course", "fields": {"name": "Atomic", "weekday": 1, "start_period": 1}},
    {"op": "create", "type": "course", "fields": {"name": "Broken", "weekday": 9, "start_period": 1}}]') $$,
  'operations[1]: weekday is a whole number from 1 to 7%', 'a batch with a bad operation fails');
select is((select public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "create", "type": "course", "fields": {"name": "Dry", "weekday": 1, "start_period": 1}}]', true)
  -> 'results' -> 0 -> 'item' ->> 'name'), 'Dry', 'a dry run answers as if it ran');

-- The term and the bell schedule ------------------------------------------------------------------------------------------
select is((select public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "set", "type": "term", "fields": {"start_date": "2027-02-24", "weeks": 19}}]') -> 'results' -> 0 -> 'item' ->> 'start_date'),
  '2027-02-22', 'the term starts on the Monday of its first week');
select is((select jsonb_array_length(public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "set", "type": "periods", "fields": {"periods": [{"start_time": "08:00", "end_time": "08:50"},
    {"start_time": "09:00", "end_time": "09:50"}, {"start_time": "10:10", "end_time": "11:00"}]}}]') -> 'results' -> 0 -> 'item' -> 'periods')),
  3, 'the agent replaces the bell schedule');
select throws_like($$ select public.agent_apply((select token from tokens where name = 'all'),
  '[{"op": "set", "type": "periods", "fields": {"periods": [{"start_time": "08:00", "end_time": "09:00"}, {"start_time": "08:30", "end_time": "09:30"}]}}]') $$,
  '%period 2 starts before period 1 ends%', 'periods don''t overlap');
select throws_ok($$ select count(*) from public.agent_activity $$, '42501', null, 'anonymous clients can''t read the activity');

-- A: what the agent did, and undo -----------------------------------------------------------------------------------------
reset role;
set local role authenticated;
set local request.jwt.claims to '{"sub": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", "role": "authenticated"}';

select is((select count(*)::int from public.courses where name in ('Atomic', 'Dry')), 0, 'nothing of the failed batch or the dry run was kept');
select is((select deleted_at is not null from public.period_times where period_index = 4), true, 'periods past the new end are marked deleted');
select is((select count(*)::int from public.agent_activity), 11, 'every change is logged');
select is((select string_agg(token_name, ',' order by token_name) from (select distinct token_name from public.agent_activity) x),
  'Adder,Editor,Muse', 'with the token that made it');
select is((select summary from public.agent_activity where item_type = 'term'), '2027-02-22, 19 weeks', 'and a line for the list');

select lives_ok($$ select public.undo_agent_activity((select id from public.agent_activity where op = 'update' and item_type = 'course')) $$,
  'the owner undoes an edit');
select is((select room || ' ' || odd_even from public.courses where name = 'Physics'), 'B2 all', 'the course is as before');
select throws_ok($$ select public.undo_agent_activity((select id from public.agent_activity where op = 'update' and item_type = 'course')) $$,
  'CT002', null, 'an undone change can''t be undone again');
select lives_ok($$ select public.undo_agent_activity((select id from public.agent_activity where op = 'delete' and item_type = 'exam')) $$,
  'undoing a delete');
select is((select deleted_at from public.exams where name = 'Calculus'), null, 'brings the exam back');
select lives_ok($$ select public.undo_agent_activity((select id from public.agent_activity where summary = 'Seminar')) $$,
  'undoing an add');
select isnt((select deleted_at from public.courses where name = 'Seminar'), null, 'deletes the course');
select lives_ok($$ select public.undo_agent_activity((select id from public.agent_activity where item_type = 'periods')) $$,
  'undoing the new bell schedule');
select is((select count(*)::int || ' ' || max(to_char(end_time, 'HH24:MI')) from public.period_times where deleted_at is null), '4 11:40',
  'restores the old one');
select lives_ok($$ select public.undo_agent_activity((select id from public.agent_activity where item_type = 'term')) $$, 'undoing the term');
select is((select start_date || ' ' || weeks from public.terms), '2026-09-07 18', 'restores its dates');

-- The phone edits the agent's to-do afterwards: its add can no longer be undone.
update public.todos set title = 'Bring ID card and pens', edited_at = now() + interval '1 hour' where title = 'Bring ID card';
select throws_ok($$ select public.undo_agent_activity((select id from public.agent_activity where op = 'create' and summary = 'Bring ID card')) $$,
  'CT001', null, 'a change edited since on the phone isn''t undone');

set local request.jwt.claims to '{"sub": "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb", "role": "authenticated"}';
select is((select count(*)::int from public.agent_activity), 0, 'another learner sees none of the activity');
select throws_ok($$ select public.undo_agent_activity((select id from public.agent_activity limit 1)) $$, 'P0002', null,
  'or undoes it');

reset role;
select * from finish();
rollback;
