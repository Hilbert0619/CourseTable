-- Run by backend-deploy.yml after a deploy: the word content and the wallpapers are there, the tables are locked down,
-- and the agent can call agent_snapshot (and, since 0.8.1, agent_apply) with its token.
select
  (select count(*)::int from public.words) as words,
  (select count(*)::int from public.book_entries where book_id = '00000000-0000-4000-8000-000000000001') as kaoyan_entries,
  (select bool_and(relrowsecurity) from pg_class
   where oid in ('public.words'::regclass, 'public.books'::regclass, 'public.book_entries'::regclass,
                 'public.review_logs'::regclass, 'public.favorites'::regclass, 'public.user_settings'::regclass,
                 'public.focus_wallpapers'::regclass)) as rls_on,
  has_table_privilege('anon', 'public.words', 'select') as anon_can_read_words,
  has_table_privilege('authenticated', 'public.review_logs', 'update') as answers_editable,
  (select count(*)::int from public.focus_wallpapers where active) as wallpapers,
  coalesce((select public from storage.buckets where id = 'wallpapers'), false) as wallpapers_bucket_public,
  -- 0.8.0: timetable sync and the agent tokens.
  (select bool_and(relrowsecurity) from pg_class
   where oid in ('public.terms'::regclass, 'public.period_times'::regclass, 'public.courses'::regclass, 'public.exams'::regclass,
                 'public.todos'::regclass, 'public.focus_sessions'::regclass, 'public.agent_tokens'::regclass)) as planner_rls_on,
  has_table_privilege('anon', 'public.courses', 'select') as anon_can_read_courses,
  has_function_privilege('anon', 'public.agent_snapshot(text, integer)', 'execute') as agent_can_read,
  -- 0.8.1: the agent's writes and their log.
  has_function_privilege('anon', 'public.agent_apply(text, jsonb, boolean)', 'execute') as agent_can_write,
  (select relrowsecurity from pg_class where oid = 'public.agent_activity'::regclass) as activity_rls_on,
  has_table_privilege('anon', 'public.agent_activity', 'select') as anon_can_read_activity
