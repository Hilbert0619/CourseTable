# CourseTable agent API

For a personal agent (such as Muse) that plans around its owner's classes: it reads the timetable, exams, to-dos
and focus history, and, if allowed, adds to-dos. Since CourseTable 0.8.0.

The data comes from **Cloud Sync** in the app (Settings → Cloud Sync, with the Words account). The agent sees what
the phone last synced: the phone syncs when the app opens or comes back to the foreground, 5 seconds after an edit,
and from Sync Now.

## 1. Setting up

1. In the app, sign in on the Words tab and turn on **Settings → Cloud Sync → Sync Timetable & To-Dos**.
2. Open **Settings → Cloud Sync → AI Agent Access → New Token**. Name it (e.g. Muse). Turn on **Can add to-dos**
   only if the agent should create to-dos.
3. Copy the token (`ctk_…`, shown once) into the agent's secret store. **Copy Setup for Your Agent** copies the
   token, the addresses and an example request in one go.
4. To stop the agent, revoke the token in the same screen: it stops working at once (HTTP 401).

The token is only a key to this API: it can't sign in to the account, see the password or change the timetable. The
server stores only its SHA-256 hash.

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
| `POST /agent-todo` | Adds a to-do (tokens with **Can add to-dos** only) |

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
owner can edit, tick off or delete it. The agent can't change or delete anything, and can add at most 50 to-dos a day.

## 5. Errors

Errors are JSON: `{"error": "invalid_token", "message": "…"}`.

| Status | `error` | When |
| --- | --- | --- |
| 400 | `bad_request` | An unknown view, a bad parameter or body |
| 401 | `missing_token`, `invalid_token` | No token, a wrong one, or a revoked one (or its account was deleted) |
| 403 | `forbidden` | `agent-todo` with a token that can't add to-dos |
| 405 | `method_not_allowed` | `agent-read` is GET, `agent-todo` POST |
| 429 | `limit_reached` | 50 to-dos from the agent in the last 24 hours |
| 502/500 | `database_error`, `internal_error` | Try again later |

## 6. Examples

```bash
TOKEN=ctk_…
BASE=https://prkvpkxrugvbmrwxehhs.supabase.co/functions/v1
curl -s -H "Authorization: Bearer $TOKEN" "$BASE/agent-read?view=now"
curl -s -H "Authorization: Bearer $TOKEN" "$BASE/agent-read?view=week&offset=1"
curl -s -X POST -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"title": "Review 50 words", "due_time": "21:00"}' "$BASE/agent-todo"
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

Ideas for the agent:
- **Vocabulary reminders around classes**: `view=now` gives `free_now` and `next_free_slot`. Remind at the start of a
  free slot of 20 minutes or more, never during `in_class` or `in_exam`.
- **Daily plan**: `view=today` in the morning: the classes, the exams, the to-dos (and overdue ones), the free slots.
- **Check-ins**: `view=focus&days=7` for the streak and today's focus time. If `focused_today` is false late in a
  free evening slot, nudge.

## 7. Reading the tables directly (option B, not recommended)

The synced tables (`terms`, `period_times`, `courses`, `exams`, `todos`, `focus_sessions`) are also readable
through the Supabase REST API with the owner's own sign-in (email + password → JWT). That gives the agent the
account's full rights and needs the password in the agent's secret store, so prefer the token API above. The
columns are in `supabase/migrations/20261217100000_planner_sync.sql`.
