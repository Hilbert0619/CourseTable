# CourseTable 0.8 — cloud sync and the agent API

Asked for by the owner on 2026-12-17 (`CourseTable-Muse接入需求.md`): CourseTable is Rain's main daily planner, and
Muse (a personal agent) needs the timetable, to-dos and focus history to time vocabulary reminders, avoid classes
and nudge in free time. Until 0.7.3 only Words synced (Supabase); the timetable and planner lived on the phone only.
Chosen: option A (agent tokens and an Edge Function), with the optional phase 2 (the agent adds to-dos) included.
The agent's side is in [agent-api.md](agent-api.md).

## 1. Server (`supabase/migrations/20261217100000_planner_sync.sql`)

Tables, each with `user_id` (row-level security: own rows only), `edited_at` (the device's edit time; a trigger drops an
update older than the row's), `updated_at` (the server's time, set by the same trigger: the pull cursor) and
`deleted_at` (soft delete; the API can't delete):

| Table | Key | From the app |
| --- | --- | --- |
| `terms` | `id` = the account's id (the app has one term) | first day (Monday of week 1), weeks, the phone's time zone |
| `period_times` | (`user_id`, `period_index`) | the bell schedule |
| `courses` | `id` | name, teacher, room, weekday 1–7, `start_period`, `length`, `first_week`/`last_week` (`week_range` "1-16" generated), `odd_even` all/odd/even, `color`, `is_highlighted` |
| `exams` | `id` | 0.7.3's final exams (not in the request, but the agent should avoid them too) |
| `todos` | `id` | title, `notes`, `due_date`, `due_time` or `after_course_id`, `completed_at`, `is_highlighted`, `source` app/muse |
| `focus_sessions` | `id` | goal, start, end, focus and planned seconds, finished |
| `agent_tokens` | `id` | name, SHA-256 of the token, its first 10 characters, scopes (`read`, `todo:write`), last used, revoked |

Differences from the request: `updated_at` is the server's, and the newest edit wins by `edited_at`, a separate
column. With one column, a late upload of an old edit would win because the server stamps it last. Course
templates (the course list) don't sync. `sync_state` isn't needed: each device keeps its own (§2).

Functions: `create_agent_token(name, scopes)` returns the token once (`ctk_` + 43 random URL-safe characters) and
allows at most 10 in use. There are also `revoke_agent_token(id)`; `agent_token_owner(token)`, which checks a token and
marks it used; `agent_snapshot(token, focus_days)`, the JSON the views are made from; and
`agent_add_todo(token, …)`, which needs `todo:write`, marks to-dos `source = 'muse'` and allows at most 50 a day. Only
the two agent functions are callable without an account.

Edge Functions (`supabase/functions`, `verify_jwt = false`): `agent-read` (views today, week, now, focus) and
`agent-todo`. They call the database functions with the publishable key, so no service-role key is used and the
database checks the token. The view logic in `_shared/agenda.ts` mirrors CourseKit: weeks from the Monday of the
start week, odd/even, class times from the periods, in progress until the end, to-dos due at their time or when their
class ends.

## 2. App

**Where:** Settings → Cloud Sync (`Views/CloudSyncViews.swift`), using the Words tab's account (one Supabase session).
Off by default for each account on each device. Turning it on uploads what this iPhone has and downloads what the
account has. Signed out, the app behaves as before; signing out keeps everything on the phone (unlike Words, which
clears its copy).

**How (`Sync/PlannerSync.swift`, `CourseKit/CloudSync.swift`):**
- The stores stay the source of truth, and nothing at the places that edit was changed. Each sync builds every row's
  content, takes a 64-bit FNV-1a fingerprint of its JSON and compares it with the fingerprint last agreed with the
  server (the shadow, in `CloudLedger`). New and changed rows, and deletions of rows the server has, go into the
  outbox with the time they were found: that is their `edited_at`. The ledger is a JSON file per account in
  Application Support/CloudSync. It survives signing out, so signing in again doesn't re-upload everything.
- Order: find edits → download each table since its cursor (minus 2 minutes of overlap) → for each row, take it,
  unless this device has a newer edit of it (`decide`) → find edits again → upload (upserts by key in batches of
  500; deletions as soft deletes, one request per batch found together).
- Before a device's first sync has finished, its edits are stamped 2000-01-01 (`firstSyncStamp`). Where the account
  already has a row, the account's version wins; a new iPhone's default term and bell schedule never replace the real
  ones. What only the device has is added.
- Dates are whole seconds in the content (focus times, `completed_at`) and times `HH:MM` both ways, so a row reads
  back with the same fingerprint.
- When: at launch and on coming to the foreground; 5 seconds after an edit (`RootView` watches the timetable, exams,
  highlights and `PlannerModel.revision`; skipped if nothing differs); Sync Now. After a failure it retries after
  30 s, 60 s, … up to 10 minutes. Offline, edits wait in the outbox ("n changes to upload").

**Agent access:** Settings → Cloud Sync → AI Agent Access lists the tokens (prefix, "Can add to-dos", last used),
makes one (shown once, with Copy Token and Copy Setup for Your Agent) and revokes one (swipe, then confirm). It also
shows the two addresses and links to agent-api.md.

**To-dos:** Planner.store V3 (a lightweight stage from V2) adds `notes` and `source`. The editor has a Notes field;
Today shows notes and **From Muse** under to-dos the agent added.

## 3. Tests

- backend.yml (local Supabase on Linux):
  - `05_planner_sync.test.sql` (pgTAP, 36): RLS, newest edit wins, the server's cursor, no deletes, token hashes
    unreadable, scopes, revoked and other users' tokens.
  - `agenda_test.ts` (Deno, 9 cases mirroring CourseKit).
  - `smoke.sh` over HTTP: sync upserts and the cursor, then every agent view (odd/even weeks, in class, free time),
    a wrong/revoked/other account's token, adding to-dos, and tokens dying with a deleted account.
- CourseKit `CloudSyncTests` (12): row JSON (nulls sent, server columns ignored, Postgres times), fingerprints, the
  ledger (first sync, edits, deletions, an edit during upload, newest wins, cursors, the first-sync stamp).
- App `PlannerSyncTests` against `DemoPlannerCloud` (the same rules in memory): turning on, a second device getting
  everything, edits and deletions both ways, newest wins, to-dos from the agent, offline then online without
  duplicates, signing out, tokens, Planner.store V2 → V3.
- `CloudSyncUITests`: screenshots `sync-<variant>-<n>-…` (en light, zh dark).

## 4. Limits

- The phone only syncs while the app runs: a to-do the agent adds reaches the phone (and its notification) the next
  time the app is opened. Push or background refresh would need a server sending notifications.
- One user per account. If a different account signs in on the same phone and turns sync on, the phone's timetable
  is uploaded to that account.
- Rows are never deleted from the server, only marked deleted (they go with the account when it is deleted).

## 5. 0.8.1: more for the agent, and the owner's improvement list

Asked for by the owner on 2026-12-19: give Muse more permissions ("adding and modifying course and final exam
information, etc."), plus the suggestions in `CourseTable-Muse接入需求.md` (now "0.8.1 改进建议": items 1–3 and 12
for 0.8.1, 4–8 for 0.9.0). Built: the permissions, items 1, 2, 3, 5 (agent completes to-dos), 6 (exams view), 10
(account switch), 11 (token expiry; last used was already shown) and 12. Left for 0.9.0: repeating to-dos (4),
class exceptions and holidays (7), Home Screen widgets for this (8), course templates in sync (9).

**Permissions (`supabase/migrations/20261219100000_agent_write.sql`).** Tokens keep `scopes`; new ones are
`todo:edit`, `timetable:write` (courses, the term, the bell schedule), `exam:write` and `delete`. Existing 0.8.0
tokens keep exactly what they had (no silent widening). The owner sets them per token when making it and can change
them later (`update_agent_token`); `expires_at` (`create_agent_token(…, expires_in_days)`) ends a token. Deleting is
its own switch, off by default. Completing any to-do (not only Muse's, as the suggestion had it) is allowed with
`todo:edit`, since "I finished it" in a chat is usually about the owner's own to-dos.

**Writes.** One database function, `agent_apply(token, operations, dry_run)`: up to 50 operations
(`create`/`update`/`delete`/`complete`/`reopen`/`set` × `todo`/`course`/`exam`/`term`/`periods`) in one transaction,
all or nothing; a dry run raises a private SQLSTATE inside a sub-block to roll back and returns the results anyway.
`agent_apply_one` checks the permission, every field (unknown fields are errors; same ranges as the app), writes with
`edited_at = now()` and logs. Values are normalised to what the phone keeps, so a row the phone downloads reads back
with the same fingerprint and isn't uploaded again: the term's start is stored as its Monday, the agent can't set the
term's name or time zone (the phone doesn't keep them), colours are 0–9. If the stamp trigger drops a write (the
phone's edit is newer), the call fails with 40001 → 409. Limits: 300 changes and 50 agent to-dos a day. Warnings
(overlapping classes or exams) are returned, not errors. 0.8.0's `agent_add_todo` now goes through the same path.
Edge Function `agent-write` takes one operation, a list, or `{"operations", "dry_run"}`; `http.ts` maps P0002 → 404
and 40001 → 409. `agent-read` gains `view=exams` and `view=timetable` (with the token's permissions and expiry).

**Activity and undo.** `agent_activity` (RLS, read-only to the owner, kept 90 days): the token's name, op, type, item
id, a summary line, and the row before and after (`to_jsonb`). `undo_agent_activity(id)` restores `before` (or
soft-deletes what the agent made; for periods it sets the old schedule again) with a new `edited_at`, unless the row's
`edited_at` is no longer the one the agent wrote (CT001 "changed since"); CT002 when undone already. The app syncs
first (so it holds the agent's version), calls undo, then syncs again.

**App.**
- AI Agent Access: permission chips on each token; a token screen (switches saved at once, expiry, Revoke); New
  Token with the switches and Expires; Recent Changes (5, then All Changes by day) with Undo and a confirmation.
- Sync freshness (item 1): a background app refresh (`io.github.hilbert0619.CourseTable.cloudSync`, asked for 30
  minutes after each sync and when the app goes to the background; iOS decides when it runs). It restores the account
  if needed, syncs, and schedules class reminders and to-do notifications (Live Activities need the app in front).
  To-dos are downloaded first. Settings shows the last sync time and the edits waiting together.
- Exam rooms (item 2): `CourseKit/ExamRooms.swift` finds room mentions (3–5 digits after a letter or Han character,
  not followed by 年/月/日/点/个…; "2-101" style; full-width digits) and compares their numbers with the exam's room.
  Only unfinished to-dos on the exam's day that are about it (its name, its course's name, or exam/考试/期末/…)
  count. A yellow line under the exam on Today and in Final Exams.
- Overdue (item 3): Today (today only) has an Overdue group, folded, with Move All to Today (timed ones keep their
  time; after-class ones keep their class if it meets today, else become "any time"), Complete All and Delete All
  (confirmed); swipe right on one to move it to today.
- Account switch (item 10): turning sync on for an account this iPhone has never synced asks first.
- No new SwiftData versions: everything new is on the server or computed.

**Tests.** `06_agent_write.test.sql` (pgTAP, 49), `smoke.sh` (agent-write over HTTP: one op, a list, dry run, all
or nothing, 403/404/405, completing, the activity list, undo, another account), `agenda_test.ts` (exams and timetable
views), CourseKit `ExamRoomTests` (5), `PlannerSyncTests` (agent edits arrive without being uploaded back, undo,
undo refused after a phone edit, permissions and expiry, first sync, overdue in bulk), `CloudSyncUITests` (Recent
Changes, undo, permissions, a token's screen, Overdue) and `ExamUITests` (the room warning).
