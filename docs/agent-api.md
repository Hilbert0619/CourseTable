# CourseTable agent API

English | [简体中文](agent-api.zh-CN.md)

For a personal agent (such as Muse) that plans around its owner's classes: it reads the timetable, exams, to-dos
and focus history and, as far as its owner allows, adds and edits to-dos, courses, the term, the bell schedule and
exams. Reading and adding to-dos since CourseTable 0.8.0; everything else since **0.8.1**.

The data comes from **Cloud Sync** in the app (Settings → Cloud Sync, with the Words account). The agent sees what
the phone last synced: the phone syncs when the app opens or comes back to the foreground, 5 seconds after an edit,
from Sync Now and (0.8.1) in a background refresh when iOS allows one. What the agent changes reaches the phone at
its next sync, like an edit from another device.

## 1. Setting up

1. In the app, sign in on the Words tab and turn on **Settings → Cloud Sync → Sync Timetable & To-Dos**.
2. Open **Settings → Cloud Sync → AI Agent Access → New Token**. Name it (e.g. Muse), turn on what it may change
   (below; all off by default: the token then only reads) and pick when it expires (never, 7, 30 or 90 days, a year).
3. Copy the token (`ctk_…`, shown once) into the agent's secret store. **Copy Setup for Your Agent** copies the
   token, what it may do, the addresses and an example request in one go.
4. Tap a token later to change what it may do; that takes effect at once. To stop the agent, revoke the token
   (swipe it, or Revoke Token on its screen): it stops working at once (HTTP 401).

| Switch in the app | Permission (`scopes`) | What the agent may do |
| --- | --- | --- |
| (always) | `read` | Every `agent-read` view |
| Add to-dos | `todo:write` | Add to-dos (`agent-todo`, or `create` a `todo` in `agent-write`) |
| Edit and complete to-dos | `todo:edit` | `update`, `complete` and `reopen` any to-do |
| Add and edit courses | `timetable:write` | `create` and `update` courses; `set` the term and the bell schedule |
| Add and edit exams | `exam:write` | `create` and `update` exams |
| Delete to-dos, courses and exams | `delete` | `delete` them |

Every change the agent makes is listed in the app under **AI Agent Access → Recent Changes** (90 days), with the
token's name, and the owner can **undo** it there: what was there before comes back, unless the item was changed
again since. The token is only a key to this API: it can't sign in to the account or see the password. The server
stores only its SHA-256 hash.

## 2. Requests

Base address: `https://prkvpkxrugvbmrwxehhs.supabase.co/functions/v1`

Every request sends the token:

```
Authorization: Bearer ctk_…
```

(`X-Agent-Token: ctk_…` works too.) No Supabase key is needed.

| Request | What it returns |
| --- | --- |
| `GET /agent-read?view=today` | Today's classes (times, rooms), exams, unfinished to-dos (and overdue ones), the week of term, free time |
| `GET /agent-read?view=week&offset=0` | Each day of this week (`offset=1` next week, `-1` last week): classes, exams, to-dos |
| `GET /agent-read?view=now` | In class or an exam right now? The current and next class, the next free time |
| `GET /agent-read?view=focus&days=7` | Focus time of the last `days` days (1–90) by day, the streak, the sessions |
| `GET /agent-read?view=exams` | 0.8.1: exams ahead with days until each and the week of term, the next one, and those of the last 30 days |
| `GET /agent-read?view=timetable` | 0.8.1: the term, the bell schedule, every course with its `id` (what `agent-write` needs), the token's permissions and expiry |
| `POST /agent-write` | 0.8.1: changes, as far as the token is allowed (§5) |
| `POST /agent-todo` | Adds a to-do (`todo:write`; the 0.8.0 way, still works) |

Optional parameters of `agent-read`:

| Parameter | Default | Meaning |
| --- | --- | --- |
| `min_minutes` | 15 | Shortest gap reported as free time |
| `day_start`, `day_end` | `07:00`, `23:00` | The part of the day free time is looked for in |
| `at` | now | Work out the view at another moment, ISO 8601 with offset, e.g. `2026-12-17T09:00:00+08:00` (URL-encode `+` as `%2B`) |

All dates are `YYYY-MM-DD` and times `HH:MM` (24-hour) **in the owner's time zone** (`time_zone` in every answer; the
phone's). Weekdays are Monday = 1 … Sunday = 7.

## 3. Rules the views follow (the same as the app)

- **Weeks of term** run Monday–Sunday; week 1 is the week of the term's first day. Before term `term.status` is
  `not_started` (with `days_until_start`), after it `finished`; there are no classes outside term.
- **Odd/even weeks**: a course with `odd_even` = `odd` meets in weeks 1, 3, 5 …, `even` in 2, 4, 6 …, within
  `first_week`–`last_week` (`week_range`, e.g. `"1-16"`).
- A class lasts from the start of its first period to the end of its last (`periods: [3, 4]`). It is in progress
  from its start until, not at, its end.
- **Free time** is the gaps of at least `min_minutes` between classes and exams within `day_start`–`day_end`. To-dos
  don't block time.
- A to-do is due at its `due_time`, or, for an after-class to-do (`after_course_id`), when that class ends that day
  (`due`). If that class doesn't meet that day, `due` is null and `missing_class` is true.

## 4. Answers

### `view=now`

```json
{
  "view": "now",
  "date": "2026-12-17",
  "now": "09:00",
  "weekday": 4,
  "time_zone": "Asia/Shanghai",
  "term": { "name": "", "start_date": "2026-09-07", "total_weeks": 18, "status": "in_progress", "week": 15, "days_until_start": null },
  "in_class": true,
  "current_class": {
    "kind": "class", "course_id": "…", "name": "Calculus", "teacher": "Li", "room": "A101",
    "date": "2026-12-17", "week": 15, "start": "08:00", "end": "09:40", "periods": [1, 2],
    "is_highlighted": false, "minutes_left": 40
  },
  "in_exam": false,
  "current_exam": null,
  "next_class": { "…": "…", "name": "English", "date": "2026-12-17", "start": "14:00", "starts_in_minutes": 300 },
  "free_now": false,
  "next_free_slot": { "date": "2026-12-17", "start": "09:40", "end": "14:00", "minutes": 260 },
  "free_slots_today": [ { "date": "2026-12-17", "start": "09:40", "end": "14:00", "minutes": 260 } ]
}
```

`next_class` looks up to 14 days ahead and `next_free_slot` up to 7 (null if none). `free_now` says whether the
owner is free at this moment.

### `view=today`

```json
{
  "view": "today", "date": "2026-12-17", "weekday": 4, "now": "07:10", "time_zone": "Asia/Shanghai",
  "term": { "…": "…", "week": 15 },
  "classes": [ { "kind": "class", "name": "Calculus", "start": "08:00", "end": "09:40", "room": "A101", "…": "…" } ],
  "exams": [ { "kind": "exam", "name": "Calculus final", "day": "2026-12-17", "start_time": "16:00", "end_time": "18:00", "room": "Hall", "seat": "12", "note": "" } ],
  "todos": [ { "id": "…", "title": "Hand in homework", "notes": "", "due_date": "2026-12-17", "due_time": null,
               "after_course_id": "…", "due": "09:40", "missing_class": false, "completed_at": null,
               "is_highlighted": false, "source": "app" } ],
  "overdue_todos": [],
  "free_slots": [ { "date": "2026-12-17", "start": "07:00", "end": "08:00", "minutes": 60 } ]
}
```

`todos` are the unfinished to-dos due today; `overdue_todos` the unfinished ones from earlier days (up to 30 days
back). `source` is `app`, or `muse` for to-dos the agent added.

### `view=week`

`start_date`/`end_date` (Monday–Sunday), `term` (its week on Monday), and `days`: seven entries with `date`,
`weekday`, `classes`, `exams` and `todos` (done ones included, with `completed_at`).

### `view=focus`

```json
{
  "view": "focus", "days": 7, "from": "2026-12-11", "to": "2026-12-17", "time_zone": "Asia/Shanghai",
  "total_seconds": 4200, "sessions_count": 4, "finished_count": 2,
  "streak_days": 3, "focused_today": true,
  "by_day": [ { "date": "2026-12-17", "focus_seconds": 1500, "sessions": 1, "finished": 1 } ],
  "sessions": [ { "id": "…", "goal": "Words", "date": "2026-12-17", "started_at": "…", "ended_at": "…",
                  "focus_seconds": 1500, "planned_seconds": 1500, "finished": true } ]
}
```

`streak_days` counts consecutive days with focus up to today. A day without focus yet today doesn't break
yesterday's streak.

### `view=exams`

```json
{
  "view": "exams", "date": "2026-12-17", "now": "07:00", "time_zone": "Asia/Shanghai",
  "next": { "id": "…", "name": "Calculus", "course_id": "…", "color": 0, "day": "2026-12-24", "start_time": "09:00",
            "end_time": "11:00", "room": "A101", "seat": "12", "note": "", "weekday": 4, "week": 16,
            "days_until": 7, "status": "upcoming" },
  "upcoming": [ { "…": "…" } ],
  "past": [ { "…": "…", "status": "finished" } ]
}
```

`status` is `upcoming`, `in_progress` or `finished`; `week` is null outside term. `past` covers the last 30 days.

### `view=timetable`

```json
{
  "view": "timetable", "date": "2026-12-17", "time_zone": "Asia/Shanghai",
  "term": { "name": "", "start_date": "2026-09-07", "total_weeks": 18, "status": "in_progress", "week": 15, "days_until_start": null },
  "periods": [ { "period_index": 1, "start_time": "08:00", "end_time": "08:45" } ],
  "courses": [ { "id": "…", "name": "Calculus", "teacher": "Li", "room": "A101", "weekday": 4, "start_period": 1,
                 "length": 2, "first_week": 1, "last_week": 16, "week_range": "1-16", "odd_even": "all",
                 "color": 0, "is_highlighted": false } ],
  "permissions": ["read", "timetable:write"],
  "token_expires_at": null
}
```

### `POST /agent-todo`

```json
{ "title": "Hand in the essay", "due_date": "2026-12-18", "due_time": "15:00", "notes": "Room 204" }
```

- `title`: required, 1–500 characters.
- `due_date`: optional; today in the owner's time zone by default.
- `due_time`: optional `HH:MM`. Instead, `after_course_id` (a `course_id` from `agent-read`) makes it due when that
  class ends. Without either, it is an "any time" to-do.
- `notes`: optional, up to 2000 characters.

Answer `201`: `{"todo": {"id": "…", "title": "…", "due_date": "…", "due_time": "15:00", "source": "muse", …}}`. The
phone shows it after its next sync, marked **From Muse**, with a notification at its time like any to-do. Its
owner can edit, tick off or delete it. At most 50 to-dos from the agent a day (either way of adding).

## 5. Changes: `POST /agent-write` (0.8.1)

One request carries one operation, a list of them, or `{"operations": [...], "dry_run": true}`:

```json
{ "op": "update", "type": "course", "id": "…", "fields": { "room": "C303" } }
```

```json
{
  "operations": [
    { "op": "create", "type": "exam", "fields": { "course_id": "…", "day": "2027-01-08", "start_time": "09:00", "end_time": "11:00", "seat": "17" } },
    { "op": "complete", "type": "todo", "id": "…" }
  ],
  "dry_run": false
}
```

- Up to **50 operations** per request, run **together: all of them or none**. If one fails, nothing is kept and the
  error names it: `"operations[1]: weekday is a whole number from 1 to 7"`.
- `dry_run: true` checks everything and answers as if it ran, but keeps nothing: use it to check a plan (e.g. a
  whole timetable read from a photo) before writing it.
- Fields not given keep their value (`update`); an unknown field is an error, so typos don't pass silently.
- At most **300 changes a day** per owner.

| `op` | `type` | Needs | `id` | `fields` |
| --- | --- | --- | --- | --- |
| `create` | `todo` | `todo:write` | — | `title` (required), `notes`, `due_date` (default today), `due_time` or `after_course_id`, `is_highlighted` |
| `update` | `todo` | `todo:edit` | the to-do's | any of the above |
| `complete` / `reopen` | `todo` | `todo:edit` | the to-do's | — |
| `create` | `course` | `timetable:write` | — | `name`, `weekday`, `start_period` (required); `length` (2), `first_week` (1), `last_week` (the term's last), `odd_even` (`all`), `teacher`, `room`, `color`, `is_highlighted` |
| `update` | `course` | `timetable:write` | the course's | any of the above |
| `create` | `exam` | `exam:write` | — | `day`, `start_time`, `end_time` (required), and `name` or `course_id`; `room`, `seat`, `note`, `color` |
| `update` | `exam` | `exam:write` | the exam's | any of the above |
| `delete` | `todo`, `course`, `exam` | `delete` | the item's | — |
| `set` | `term` | `timetable:write` | — | `start_date` (any day of week 1: stored as its Monday), `weeks` (1–30) |
| `set` | `periods` | `timetable:write` | — | `periods`: the whole bell schedule, `[{"start_time": "08:00", "end_time": "08:45"}, …]`, 1–16 in order, not overlapping |

Rules (the same as the app's):
- Dates `YYYY-MM-DD`, times `HH:MM` (24-hour), weekdays Monday = 1 … Sunday = 7, in the owner's time zone.
- A to-do has a `due_time` **or** an `after_course_id` (due when that class ends that day), or neither ("any time").
  Setting one clears the other; `null` clears it.
- A course's periods must be in the bell schedule (`view=timetable` → `periods`); `first_week` ≤ `last_week`
  (1–60). `color` is 0–9 or a name: coral, orange, mustard, green, teal, blue, indigo, purple, pink, slate; a new
  course without one gets the colour used least.
- An exam picked from a course (`course_id`) takes the course's name, colour and room unless given; it ends after
  it starts.
- Deleting a course leaves its to-dos ("its class was removed" in the app) and exams. Deletes are soft: undo brings
  the item back.
- A `set periods` with fewer periods than before removes the rest from the end.

Answer `200`:

```json
{
  "dry_run": false,
  "results": [
    { "op": "create", "type": "course", "id": "…",
      "item": { "id": "…", "name": "Seminar", "weekday": 4, "start_period": 2, "length": 1, "color": 4, "…": "…" },
      "warnings": ["overlaps Calculus on the same day and periods"] }
  ]
}
```

`item` is the item as `agent-read` shows it (for a delete: `{"id", "name" or "title", "deleted": true}`).
`warnings` don't stop the change: a course overlapping another class in the same weeks, or an exam overlapping
another exam. Tell the owner about them.

## 6. Errors

Errors are JSON: `{"error": "invalid_token", "message": "…"}`.

| Status | `error` | When |
| --- | --- | --- |
| 400 | `bad_request` | An unknown view, a bad parameter, body or field (the message says which, e.g. `operations[0]: unknown field teachr; allowed: …`) |
| 401 | `missing_token`, `invalid_token` | No token, a wrong one, a revoked or expired one (or its account was deleted) |
| 403 | `forbidden` | The token lacks the permission (the message names it; the owner can turn it on) |
| 404 | `not_found` | No such to-do, course or exam for this owner (or it was deleted) |
| 405 | `method_not_allowed` | `agent-read` is GET, `agent-todo` and `agent-write` POST |
| 409 | `conflict` | The phone changed the same item at the same moment: read it again and retry |
| 429 | `limit_reached` | 50 to-dos or 300 changes from the agent in the last 24 hours |
| 502/500 | `database_error`, `internal_error` | Try again later |

## 7. Examples

```bash
TOKEN=ctk_…
BASE=https://prkvpkxrugvbmrwxehhs.supabase.co/functions/v1
curl -s -H "Authorization: Bearer $TOKEN" "$BASE/agent-read?view=now"
curl -s -H "Authorization: Bearer $TOKEN" "$BASE/agent-read?view=week&offset=1"
curl -s -X POST -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"title": "Review 50 words", "due_time": "21:00"}' "$BASE/agent-todo"
# 0.8.1: the exam's room changed; tick off a to-do
curl -s -X POST -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '[{"op": "update", "type": "exam", "id": "EXAM_ID", "fields": {"room": "W6102"}},
       {"op": "complete", "type": "todo", "id": "TODO_ID"}]' "$BASE/agent-write"
```

```python
import requests

BASE = "https://prkvpkxrugvbmrwxehhs.supabase.co/functions/v1"
HEADERS = {"Authorization": f"Bearer {TOKEN}"}  # TOKEN from the agent's secret store

now = requests.get(f"{BASE}/agent-read", params={"view": "now"}, headers=HEADERS, timeout=10).json()
if not now["in_class"] and now["free_now"]:
    slot = now["next_free_slot"]
    print(f"Free until {slot['end']}: time for vocabulary")
```

```python
# 0.8.1: a new term's timetable, checked first, then written.
plan = {"operations": [
    {"op": "set", "type": "term", "fields": {"start_date": "2027-02-22", "weeks": 18}},
    {"op": "create", "type": "course", "fields": {"name": "Linear Algebra", "weekday": 1, "start_period": 1,
                                                  "length": 2, "room": "A203", "teacher": "Chen"}},
    {"op": "create", "type": "course", "fields": {"name": "Physics Lab", "weekday": 3, "start_period": 5,
                                                  "length": 3, "odd_even": "even", "room": "Lab 3"}},
], "dry_run": True}
check = requests.post(f"{BASE}/agent-write", json=plan, headers=HEADERS, timeout=10)
check.raise_for_status()  # 400 says which operation is wrong
plan["dry_run"] = False
done = requests.post(f"{BASE}/agent-write", json=plan, headers=HEADERS, timeout=10).json()
warnings = [w for r in done["results"] for w in r["warnings"]]
```

Ideas for the agent:
- **Vocabulary reminders around classes**: `view=now` gives `free_now` and `next_free_slot`. Remind at the start of a
  free slot of 20 minutes or more, never during `in_class` or `in_exam`.
- **Daily plan**: `view=today` in the morning: the classes, the exams, the to-dos (and overdue ones), the free slots.
- **Check-ins**: `view=focus&days=7` for the streak and today's focus time. If `focused_today` is false late in a
  free evening slot, nudge.
- **"I'm done"** in a chat: `complete` the to-do (`todo:edit`), so the phone ticks it off too.
- **Exam season**: `view=exams` for the countdown; when a notice moves an exam, `update` its room or time
  (`exam:write`) and tell the owner. The app warns in yellow when a to-do on an exam's day names another room.
- **A new term**: read the timetable from a photo or the school's page, `dry_run` it, then write it in one request.
- Before changing something, read it (`view=timetable`, `today`, `week` or `exams`) for its `id`, and say what you
  changed: the owner sees every change in Recent Changes and can undo it.

## 8. Reading the tables directly (option B, not recommended)

The synced tables (`terms`, `period_times`, `courses`, `exams`, `todos`, `focus_sessions`) are also readable
through the Supabase REST API with the owner's own sign-in (email + password → JWT). That gives the agent the
account's full rights and needs the password in the agent's secret store, so prefer the token API above. The
columns are in `supabase/migrations/20261217100000_planner_sync.sql`.
