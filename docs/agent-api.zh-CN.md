# CourseTable 助手 API

[English](agent-api.md) | 简体中文

给围绕主人课表做安排的个人助手（比如 Muse）用：它可以读取课表、考试、待办和专注记录，并在主人允许的范围内添加和修改待办、
课程、学期、作息时间和考试。读取和添加待办从 CourseTable 0.8.0 起支持，其余从 **0.8.1** 起支持。

数据来自 App 里的**云同步**（设置 → 云同步，使用「单词」页的账号）。助手看到的是手机最近一次同步的内容：手机会在打开 App 或
回到前台时、改动 5 秒后、点「立即同步」时同步，0.8.1 起还会在 iOS 允许时做后台刷新。助手做的改动会在手机下次同步时到达，
就像另一台设备上的改动一样。

## 1. 设置

1. 在 App 的单词页登录，打开**设置 → 云同步 → 同步课表和待办**。
2. 打开**设置 → 云同步 → AI 助手访问 → 新建令牌**。起个名字（比如 Muse），打开允许它改的内容（见下表；默认全部关闭，
   这时令牌只能读取），再选择到期时间（永不、7 天、30 天、90 天或一年）。
3. 把令牌（`ctk_…`，只显示这一次）复制到助手的密钥存储里。**拷贝给 AI 助手的设置**会一次复制令牌、允许的操作、接口地址和请求示例。
4. 之后轻点令牌即可修改它的权限，立即生效。要停用助手就撤销令牌（左滑，或在令牌页点「撤销令牌」），撤销后立即失效（HTTP 401）。

| App 里的开关 | 权限（`scopes`） | 助手可以做什么 |
| --- | --- | --- |
| （始终） | `read` | 所有 `agent-read` 视图 |
| 添加待办 | `todo:write` | 添加待办（`agent-todo`，或在 `agent-write` 里 `create` 一个 `todo`） |
| 编辑和完成待办 | `todo:edit` | 对任意待办 `update`、`complete`、`reopen` |
| 添加和编辑课程 | `timetable:write` | `create`、`update` 课程；`set` 学期和作息时间 |
| 添加和编辑考试 | `exam:write` | `create`、`update` 考试 |
| 删除待办、课程和考试 | `delete` | `delete` 它们 |

助手做的每一次改动都会列在 App 的 **AI 助手访问 → 最近改动**里（保留 90 天），注明是哪个令牌做的，主人可以在那里**撤销**：
恢复改动前的样子，除非这一项之后又被改过。令牌只是这个 API 的钥匙，不能登录账号，也看不到密码。服务器只保存它的 SHA-256 哈希。

## 2. 请求

基础地址：`https://prkvpkxrugvbmrwxehhs.supabase.co/functions/v1`

每个请求都要带上令牌：

```
Authorization: Bearer ctk_…
```

（也可以用 `X-Agent-Token: ctk_…`。）不需要 Supabase 的 key。

| 请求 | 返回 |
| --- | --- |
| `GET /agent-read?view=today` | 今天的课（时间、教室）、考试、未完成的待办（含逾期的）、教学周、空闲时间 |
| `GET /agent-read?view=week&offset=0` | 本周每一天（`offset=1` 下周，`-1` 上周）的课、考试、待办 |
| `GET /agent-read?view=now` | 现在是否在上课或考试？当前和下一节课，下一段空闲时间 |
| `GET /agent-read?view=focus&days=7` | 最近 `days` 天（1–90）每天的专注时间、连续天数和每次专注 |
| `GET /agent-read?view=exams` | 0.8.1：之后的考试（距今几天、第几教学周）、最近的一场，以及最近 30 天考过的 |
| `GET /agent-read?view=timetable` | 0.8.1：学期、作息时间、每门课及其 `id`（`agent-write` 要用），以及令牌的权限和到期时间 |
| `POST /agent-write` | 0.8.1：在令牌允许的范围内修改数据（§5） |
| `POST /agent-todo` | 添加一条待办（需要 `todo:write`；0.8.0 的接口，仍然可用） |

`agent-read` 的可选参数：

| 参数 | 默认 | 含义 |
| --- | --- | --- |
| `min_minutes` | 15 | 算作空闲时间的最短空档 |
| `day_start`、`day_end` | `07:00`、`23:00` | 在一天中的哪段时间里找空闲 |
| `at` | 现在 | 按另一个时刻计算视图，ISO 8601 带时区偏移，比如 `2026-12-17T09:00:00+08:00`（URL 里 `+` 写成 `%2B`） |

所有日期都是 `YYYY-MM-DD`，时间是 `HH:MM`（24 小时制），**以主人所在时区为准**（每个返回里都有 `time_zone`，即手机的时区）。
星期一 = 1 … 星期日 = 7。

## 3. 视图遵循的规则（和 App 一致）

- **教学周**从周一到周日，第 1 周是学期第一天所在的那一周。开学前 `term.status` 为 `not_started`（附 `days_until_start`），
  学期结束后为 `finished`；学期外没有课。
- **单双周**：`odd_even` 为 `odd` 的课在第 1、3、5…… 周上，`even` 在第 2、4、6…… 周上，都限于 `first_week`–`last_week`
  之内（`week_range`，比如 `"1-16"`）。
- 一节课从第一节的开始持续到最后一节的结束（`periods: [3, 4]`）。从开始时刻到结束时刻之前都算正在上课，结束那一刻不算。
- **空闲时间**是 `day_start`–`day_end` 之内、课和考试之间至少 `min_minutes` 分钟的空档。待办不占时间。
- 待办在 `due_time` 到期；「下课后」的待办（`after_course_id`）在当天那节课下课时到期（`due`）。如果那天没有这节课，
  `due` 为 null，`missing_class` 为 true。

## 4. 返回内容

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
    "kind": "class", "course_id": "…", "name": "高等数学", "teacher": "李", "room": "A101",
    "date": "2026-12-17", "week": 15, "start": "08:00", "end": "09:40", "periods": [1, 2],
    "is_highlighted": false, "minutes_left": 40
  },
  "in_exam": false,
  "current_exam": null,
  "next_class": { "…": "…", "name": "大学英语", "date": "2026-12-17", "start": "14:00", "starts_in_minutes": 300 },
  "free_now": false,
  "next_free_slot": { "date": "2026-12-17", "start": "09:40", "end": "14:00", "minutes": 260 },
  "free_slots_today": [ { "date": "2026-12-17", "start": "09:40", "end": "14:00", "minutes": 260 } ]
}
```

`next_class` 最多往后找 14 天，`next_free_slot` 最多 7 天（找不到为 null）。`free_now` 表示主人此刻是否空闲。

### `view=today`

```json
{
  "view": "today", "date": "2026-12-17", "weekday": 4, "now": "07:10", "time_zone": "Asia/Shanghai",
  "term": { "…": "…", "week": 15 },
  "classes": [ { "kind": "class", "name": "高等数学", "start": "08:00", "end": "09:40", "room": "A101", "…": "…" } ],
  "exams": [ { "kind": "exam", "name": "高数期末", "day": "2026-12-17", "start_time": "16:00", "end_time": "18:00", "room": "礼堂", "seat": "12", "note": "" } ],
  "todos": [ { "id": "…", "title": "交作业", "notes": "", "due_date": "2026-12-17", "due_time": null,
               "after_course_id": "…", "due": "09:40", "missing_class": false, "completed_at": null,
               "is_highlighted": false, "source": "app" } ],
  "overdue_todos": [],
  "free_slots": [ { "date": "2026-12-17", "start": "07:00", "end": "08:00", "minutes": 60 } ]
}
```

`todos` 是今天到期、还没完成的待办；`overdue_todos` 是之前（最多 30 天内）没完成的。`source` 为 `app`，助手添加的为 `muse`。

### `view=week`

包含 `start_date`/`end_date`（周一到周日）、`term`（以周一为准的教学周）和 `days`：七项，每项有 `date`、`weekday`、`classes`、
`exams` 和 `todos`（包括已完成的，带 `completed_at`）。

### `view=focus`

```json
{
  "view": "focus", "days": 7, "from": "2026-12-11", "to": "2026-12-17", "time_zone": "Asia/Shanghai",
  "total_seconds": 4200, "sessions_count": 4, "finished_count": 2,
  "streak_days": 3, "focused_today": true,
  "by_day": [ { "date": "2026-12-17", "focus_seconds": 1500, "sessions": 1, "finished": 1 } ],
  "sessions": [ { "id": "…", "goal": "背单词", "date": "2026-12-17", "started_at": "…", "ended_at": "…",
                  "focus_seconds": 1500, "planned_seconds": 1500, "finished": true } ]
}
```

`streak_days` 是截至今天连续有专注的天数。今天还没专注不会打断到昨天为止的连续记录。

### `view=exams`

```json
{
  "view": "exams", "date": "2026-12-17", "now": "07:00", "time_zone": "Asia/Shanghai",
  "next": { "id": "…", "name": "高等数学", "course_id": "…", "color": 0, "day": "2026-12-24", "start_time": "09:00",
            "end_time": "11:00", "room": "A101", "seat": "12", "note": "", "weekday": 4, "week": 16,
            "days_until": 7, "status": "upcoming" },
  "upcoming": [ { "…": "…" } ],
  "past": [ { "…": "…", "status": "finished" } ]
}
```

`status` 为 `upcoming`（未开始）、`in_progress`（进行中）或 `finished`（已结束）；学期外 `week` 为 null。`past` 包括最近 30 天的。

### `view=timetable`

```json
{
  "view": "timetable", "date": "2026-12-17", "time_zone": "Asia/Shanghai",
  "term": { "name": "", "start_date": "2026-09-07", "total_weeks": 18, "status": "in_progress", "week": 15, "days_until_start": null },
  "periods": [ { "period_index": 1, "start_time": "08:00", "end_time": "08:45" } ],
  "courses": [ { "id": "…", "name": "高等数学", "teacher": "李", "room": "A101", "weekday": 4, "start_period": 1,
                 "length": 2, "first_week": 1, "last_week": 16, "week_range": "1-16", "odd_even": "all",
                 "color": 0, "is_highlighted": false } ],
  "permissions": ["read", "timetable:write"],
  "token_expires_at": null
}
```

### `POST /agent-todo`

```json
{ "title": "交论文", "due_date": "2026-12-18", "due_time": "15:00", "notes": "204 教室" }
```

- `title`：必填，1–500 个字符。
- `due_date`：可选，默认是主人时区的今天。
- `due_time`：可选，`HH:MM`。也可以改用 `after_course_id`（`agent-read` 里的 `course_id`），表示那节课下课时到期。两者都不给
  就是「随时」待办。
- `notes`：可选，最多 2000 个字符。

返回 `201`：`{"todo": {"id": "…", "title": "…", "due_date": "…", "due_time": "15:00", "source": "muse", …}}`。手机下次同步后
会显示它，标上**来自 Muse**，并像其他待办一样到时提醒。主人可以编辑、勾掉或删除它。助手每天最多添加 50 条待办（两种方式合计）。

## 5. 修改数据：`POST /agent-write`（0.8.1）

一个请求可以带一个操作、一组操作，或者 `{"operations": [...], "dry_run": true}`：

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

- 每个请求最多 **50 个操作**，**要么全部生效，要么全部不生效**。只要有一个出错，就什么都不保存，错误信息会指出是哪一个：
  `"operations[1]: weekday is a whole number from 1 to 7"`。
- `dry_run: true` 会完整检查并按执行后的结果返回，但不保存任何东西：可以用它先检查一个计划（比如从照片识别出的整张课表），再真正写入。
- `update` 时没给的字段保持原样；不认识的字段会报错，免得拼写错误被悄悄忽略。
- 每位主人每天最多 **300 次改动**。

| `op` | `type` | 需要权限 | `id` | `fields` |
| --- | --- | --- | --- | --- |
| `create` | `todo` | `todo:write` | — | `title`（必填）、`notes`、`due_date`（默认今天）、`due_time` 或 `after_course_id`、`is_highlighted` |
| `update` | `todo` | `todo:edit` | 待办的 | 以上任意字段 |
| `complete` / `reopen` | `todo` | `todo:edit` | 待办的 | — |
| `create` | `course` | `timetable:write` | — | `name`、`weekday`、`start_period`（必填）；`length`（默认 2）、`first_week`（1）、`last_week`（学期最后一周）、`odd_even`（`all`）、`teacher`、`room`、`color`、`is_highlighted` |
| `update` | `course` | `timetable:write` | 课程的 | 以上任意字段 |
| `create` | `exam` | `exam:write` | — | `day`、`start_time`、`end_time`（必填），以及 `name` 或 `course_id`；`room`、`seat`、`note`、`color` |
| `update` | `exam` | `exam:write` | 考试的 | 以上任意字段 |
| `delete` | `todo`、`course`、`exam` | `delete` | 该项的 | — |
| `set` | `term` | `timetable:write` | — | `start_date`（第 1 周的任意一天，保存为那周的周一）、`weeks`（1–30） |
| `set` | `periods` | `timetable:write` | — | `periods`：完整的作息时间，`[{"start_time": "08:00", "end_time": "08:45"}, …]`，1–16 节，按顺序且不重叠 |

规则（和 App 一致）：
- 日期 `YYYY-MM-DD`，时间 `HH:MM`（24 小时制），星期一 = 1 … 星期日 = 7，都以主人所在时区为准。
- 待办要么有 `due_time`，要么有 `after_course_id`（当天那节课下课时到期），要么都没有（「随时」）。设置其中一个会清掉另一个；
  传 `null` 表示清除。
- 课程的节次必须在作息时间之内（见 `view=timetable` 的 `periods`）；`first_week` ≤ `last_week`（1–60）。`color` 可以是 0–9，
  也可以是颜色名：coral、orange、mustard、green、teal、blue、indigo、purple、pink、slate；新课程不指定颜色时，用其他课程用得最少的颜色。
- 从课程创建的考试（给了 `course_id`）会沿用课程的名称、颜色和教室，除非另外指定；考试的结束时间必须晚于开始时间。
- 删除课程不会删掉它的待办（App 里会显示「对应的课程已删除」）和考试。删除都是软删除，撤销后可以恢复。
- `set periods` 给的节数比原来少时，多出来的节次会从末尾删掉。

返回 `200`：

```json
{
  "dry_run": false,
  "results": [
    { "op": "create", "type": "course", "id": "…",
      "item": { "id": "…", "name": "研讨课", "weekday": 4, "start_period": 2, "length": 1, "color": 4, "…": "…" },
      "warnings": ["overlaps Calculus on the same day and periods"] }
  ]
}
```

`item` 是该项在 `agent-read` 里的样子（删除时为 `{"id", "name" 或 "title", "deleted": true}`）。`warnings` 不会阻止改动：比如新课程
和同一周次里的另一节课时间重叠，或考试和另一场考试重叠。请把这些提醒告诉主人。

## 6. 错误

错误以 JSON 返回：`{"error": "invalid_token", "message": "…"}`。

| 状态码 | `error` | 什么时候 |
| --- | --- | --- |
| 400 | `bad_request` | 未知的视图，或参数、请求体、字段有误（信息里会说明，比如 `operations[0]: unknown field teachr; allowed: …`） |
| 401 | `missing_token`、`invalid_token` | 没带令牌、令牌错误、已撤销或已过期（或账号已删除） |
| 403 | `forbidden` | 令牌没有所需权限（信息里会写明是哪个权限，主人可以在 App 里打开） |
| 404 | `not_found` | 这位主人没有这条待办、这门课或这场考试（或已被删除） |
| 405 | `method_not_allowed` | `agent-read` 用 GET，`agent-todo` 和 `agent-write` 用 POST |
| 409 | `conflict` | 手机恰好在同一时刻改了同一项：重新读取后再试 |
| 429 | `limit_reached` | 过去 24 小时内助手已添加 50 条待办或做了 300 次改动 |
| 502/500 | `database_error`、`internal_error` | 稍后再试 |

## 7. 示例

```bash
TOKEN=ctk_…
BASE=https://prkvpkxrugvbmrwxehhs.supabase.co/functions/v1
curl -s -H "Authorization: Bearer $TOKEN" "$BASE/agent-read?view=now"
curl -s -H "Authorization: Bearer $TOKEN" "$BASE/agent-read?view=week&offset=1"
curl -s -X POST -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"title": "背 50 个单词", "due_time": "21:00"}' "$BASE/agent-todo"
# 0.8.1：考场改了；勾掉一条待办
curl -s -X POST -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '[{"op": "update", "type": "exam", "id": "EXAM_ID", "fields": {"room": "西6102"}},
       {"op": "complete", "type": "todo", "id": "TODO_ID"}]' "$BASE/agent-write"
```

```python
import requests

BASE = "https://prkvpkxrugvbmrwxehhs.supabase.co/functions/v1"
HEADERS = {"Authorization": f"Bearer {TOKEN}"}  # TOKEN 从助手的密钥存储里读取

now = requests.get(f"{BASE}/agent-read", params={"view": "now"}, headers=HEADERS, timeout=10).json()
if not now["in_class"] and now["free_now"]:
    slot = now["next_free_slot"]
    print(f"空闲到 {slot['end']}：可以背单词了")
```

```python
# 0.8.1：新学期的课表，先检查，再写入。
plan = {"operations": [
    {"op": "set", "type": "term", "fields": {"start_date": "2027-02-22", "weeks": 18}},
    {"op": "create", "type": "course", "fields": {"name": "线性代数", "weekday": 1, "start_period": 1,
                                                  "length": 2, "room": "A203", "teacher": "陈"}},
    {"op": "create", "type": "course", "fields": {"name": "物理实验", "weekday": 3, "start_period": 5,
                                                  "length": 3, "odd_even": "even", "room": "实验楼 3"}},
], "dry_run": True}
check = requests.post(f"{BASE}/agent-write", json=plan, headers=HEADERS, timeout=10)
check.raise_for_status()  # 400 时会说明是哪个操作有问题
plan["dry_run"] = False
done = requests.post(f"{BASE}/agent-write", json=plan, headers=HEADERS, timeout=10).json()
warnings = [w for r in done["results"] for w in r["warnings"]]
```

给助手的一些思路：
- **围绕上课提醒背单词**：`view=now` 里有 `free_now` 和 `next_free_slot`。在 20 分钟以上的空档开始时提醒，`in_class` 或
  `in_exam` 时绝不打扰。
- **每日计划**：早上读 `view=today`：今天的课、考试、待办（含逾期的）和空闲时间。
- **督促打卡**：用 `view=focus&days=7` 看连续天数和今天的专注时间。晚上有空档而 `focused_today` 还是 false 时，提醒一下。
- 主人在聊天里说**「做完了」**：对那条待办 `complete`（需要 `todo:edit`），手机上也会一起勾掉。
- **考试周**：用 `view=exams` 做倒计时；通知改了考场或时间时，`update` 那场考试（需要 `exam:write`）并告诉主人。
  考试当天如果有待办写了另一个教室，App 会用黄色提醒。
- **新学期**：从照片或学校网页读出课表，先 `dry_run`，再一次写入。
- 改东西之前先读取（`view=timetable`、`today`、`week` 或 `exams`）拿到 `id`，改完告诉主人改了什么：主人能在「最近改动」里看到
  每一次改动，并且可以撤销。

## 8. 直接读表（方案 B，不推荐）

同步的表（`terms`、`period_times`、`courses`、`exams`、`todos`、`focus_sessions`）也可以用主人自己的登录（邮箱 + 密码 → JWT）
通过 Supabase REST API 读取。但这样助手会拥有账号的全部权限，还得把密码放进助手的密钥存储，所以请优先使用上面的令牌 API。
各列的定义见 `supabase/migrations/20261217100000_planner_sync.sql`。
