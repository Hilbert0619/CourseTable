# Session Handoff — CourseTable (iOS 0.8.1 built — Muse may add and edit to-dos, courses and exams per token, with Recent Changes and undo; background sync, exam room warnings, Overdue — its backend NOT deployed yet; 0.8.0 deployed 2026-12-18; device tests pending · Android StudyHour stopped 2026-11-30)

Date: 2026-12-18 (iOS 0.8.1); Android stopped at 0.7.1 (2026-10-22) · Repo: `D:\Projects\CourseTable` → https://github.com/Hilbert0619/CourseTable (public), branch `main`

## iOS 0.8.1: more permissions for Muse, and the owner's improvement list (backend not deployed; waiting for the owner)

The owner's request of 2026-12-18: give Muse more permissions ("adding and modifying course and final exam
information, etc.") plus the suggestions in `C:\Users\AI\Downloads\CourseTable-Muse接入需求.md` (now titled
"0.8.1 改进建议"). Built as **0.8.1 (build 15)** on branch `ios-0.8.1` (worktree `D:\Projects\CourseTable-ios07`);
design in [`docs/design-0.8.md`](docs/design-0.8.md) §5, the agent's guide [`docs/agent-api.md`](docs/agent-api.md)
and now [`docs/agent-api.zh-CN.md`](docs/agent-api.zh-CN.md) (item 12).
1. **Permissions per token** (migration `20261218100000_agent_write.sql`): `todo:write` (0.8.0), `todo:edit`
   (edit/complete/reopen any to-do), `timetable:write` (courses, term, bell schedule), `exam:write`, `delete` (off
   by default). Set when making a token, changeable on its screen (`update_agent_token`); tokens can **expire**
   (7/30/90/365 days). 0.8.0 tokens keep exactly what they had.
2. **`agent-write`** Edge Function → `agent_apply(token, operations, dry_run)`: up to 50 operations, all or nothing,
   dry run, field checks with the app's ranges (unknown fields refused), warnings for overlaps, 300 changes and 50
   agent to-dos a day, 404/409 errors. Values are normalised to what the phone keeps (term start → Monday; colours
   0–9) so downloads aren't uploaded back. `agent-read` gains `view=exams` and `view=timetable`.
3. **Recent Changes and undo**: `agent_activity` (90 days, owner read-only); `undo_agent_activity` restores the row
   unless it changed since (CT001) or was undone (CT002). App: AI Agent Access → Recent Changes / All Changes, Undo
   with a confirmation (sync, undo, sync).
4. Improvement items: **background refresh** `io.github.hilbert0619.CourseTable.cloudSync` (syncs, then schedules
   class reminders and to-do notifications) and to-dos pulled first; Settings shows the last sync and pending edits
   together (1). **Exam room warning** in yellow on Today and Final Exams (`CourseKit/ExamRooms.swift`) (2). Today's
   folded **Overdue** group with Move All to Today / Complete All / Delete All, swipe right to move one (3). Agent
   completes to-dos (5), exams view (6), a confirmation before an account's first sync on this iPhone (10), token
   expiry (11), the Chinese agent guide (12). Left for 0.9.0: repeating to-dos, class exceptions/holidays, widgets
   for agent info, course templates in sync.
- CI: Backend 50283251906 (pgTAP 154 incl. `06_agent_write` 49; Deno 11; smoke with every agent-write case; lint).
  CourseKit 50285112904 (ExamRoomTests 5). iOS 50285096791 (PlannerSyncTests incl. the 4 new ones). Screenshots:
  SCREENSHOTS_RUN.
- **Not deployed**: the app works against the 0.8.0 backend except the new parts (permissions, Recent Changes, expiry
  and undo fail with "the server isn't set up" style errors until `backend-deploy.yml` runs). Ask the owner first.

## iOS 0.8.0: cloud sync and the agent API for Muse (deployed; waiting for the owner's device test)

The owner's request of 2026-12-17 (`C:\Users\AI\Downloads\CourseTable-Muse接入需求.md`): CourseTable is Rain's main
planner, and Muse (a personal agent) needs the timetable, to-dos and focus history. Built as **0.8.0 (build 14)** on
branch `ios-0.8.0` (worktree `D:\Projects\CourseTable-ios07`). Design and decisions are in
[`docs/design-0.8.md`](docs/design-0.8.md); the agent's guide is [`docs/agent-api.md`](docs/agent-api.md):
1. **Cloud Sync** (Settings → Cloud Sync, with the Words account; off until turned on): term, period times,
   courses (with Highlight), exams, to-dos (notes, source) and focus history go to Supabase. The phone stays the
   source of truth and works offline. Each sync compares fingerprints with the ledger, so no edit site was changed. The newest
   edit wins (`edited_at`); `updated_at` is the server's (the cursor); deletes are soft. Before a device's
   first sync has finished, the account wins. Sync runs at launch, on coming to the foreground, 5 s after an edit,
   and from Sync Now; after a failure it retries. Signing out keeps everything here.
2. **AI Agent Access** (Settings → Cloud Sync): tokens `ctk_…` (shown once; hash stored; at most 10), optionally
   **Can add to-dos**; revoke by swiping. Edge Functions **agent-read** (`view=today|week|now|focus`: classes with
   odd/even weeks, exams, to-dos, free slots, focus streak) and **agent-todo** (to-dos marked `source = muse`, at most
   50 a day). No service-role key is used: the functions call `agent_snapshot` / `agent_add_todo` with the publishable
   key, and the database checks the token.
3. To-dos have **Notes**, and **From Muse** under the agent's ones (Planner.store **V3**, lightweight from V2).
- **Deployed 2026-12-18** (the owner asked): Backend deploy run 50248867030 on main, sign-in settings untouched.
  It applied migration `20261217100000_planner_sync.sql` and deployed agent-read and agent-todo. Its check: words 4801,
  RLS on the new tables, anon can't read courses, agent can call agent_snapshot, agent-read without a token 401. The
  first try (50245665662) failed at Link: the 2026-09-30 SUPABASE_ACCESS_TOKEN was invalid; the owner set a new one.
  Checked from this PC with public requests only: no token / a fake token (Bearer or X-Agent-Token) → 401
  `invalid_token` (the hosted function reaches the database with the publishable key), unknown view 400, agent-todo
  GET 405, anonymous REST on courses / agent_tokens and create_agent_token → permission denied. **Not yet tried with
  a real token**: that is step 3 of the owner's checklist.
- CI: Backend (local stack) 50231296432: pgTAP, Deno, smoke incl. every agent case. CourseKit 50235698537;
  iOS 50233619117 (PlannerSyncTests 8, all app tests). Screenshots 50238031154 (CloudSyncUITests, en light + zh dark) and 50240406781 (LookUITests: every tab unchanged),
  all checked. **IPA 0.8.0 (build 14)**: run 50242921094 on main, saved as `C:\Users\AI\Downloads\CourseTable\CourseTable-0.8.0.ipa`.
- Limits: the phone syncs only while the app runs, so an agent to-do arrives when the app is next opened. Course
  templates don't sync.

## iOS 0.7.3 (waiting for the owner's device test)

The owner's requests of 2026-11-30 (with a screenshot of the class Live Activity on the Lock Screen and, as a style
reference, a Uiverse loader by dexter-st), built as **0.7.3 (build 13)** on branch `ios-0.7.3` (worktree
`D:\Projects\CourseTable-ios07`); details in [`docs/design-0.7.md`](docs/design-0.7.md) §7:
1. **No countdown to the end of class**: the Lock Screen and the expanded island show "Until 21:37", the room and
   the progress bar during class, no "Ends in 9:39". "Starts in" before class stays.
2. **Final Exams** in the timetable, like courses but standing out, **no reminders** (the owner's call): CourseKit
   `Exam` (9 tests), `ExamRecord` in the timetable store; a glowing Final Exams strip above the days, exam blocks on
   the grid in their week (own times, over classes), the exam list (+ → Final Exams) and editor (+ → New Exam), the
   day's exams on Today.
3. **Highlight** switch for courses and to-dos: the same flowing glow round the block and the Today row
   (`CourseRecord.isHighlighted`; to-dos in Planner schema **V2**, lightweight stage from V1).
4. The glow: Siri's colours turning round the outline with a breathing halo (`Views/FlowingGlow.swift`; Reduce
   Motion stills it).
- **Android is no longer maintained** (the owner, 2026-11-30): only the iOS IPA gets updates. Prompt B is retired.
- CI: CourseKit 46465480875, iOS 46465460664 (attempt 2; the first got no macOS runner), screenshots 46484418679 (ExamUITests + LiveActivityUITests) and 46489630304 (the expanded island's progress bar; one launch timed out in the Simulator, screenshots fine). **IPA 0.7.3 (build 13)**: run 46570078237 on main (2026-11-30, after one try paused for want of a macOS runner), saved as
  `C:\Users\AI\Downloads\CourseTable\CourseTable-0.7.3.ipa`. Checklist below (0.7.2's and 0.7.1's device tests
  are still unreported: go through those lists too).

## Android: StudyHour 0.7.1 (2026-10-22, the last Android build; not maintained since 2026-11-30)

The owner's choices ([`docs/android-port-0.6-0.7.md`](docs/android-port-0.6-0.7.md) §3): **Haze** for the glass,
**glass by default**; **two APKs**; the Countdown Island **stays apart**; the **iOS icon**. Both APKs are built:
- **StudyHour 0.6.0 (8)** = iOS 0.6.0–0.7.0: the new icon, Focus wallpapers (one downloaded ahead), deleting focus
  sessions and All Sessions, Settings → Storage, the visual pass. CI: branch 39661839070 / 39674220972, main
  39674638097; CourseKit 39674638104 (the new shared `backgrounds.json`, also read by a Swift test). APK
  `C:\Users\AI\Downloads\CourseTable\StudyHour-0.6.0-debug-48.apk`.
- **StudyHour 0.7.0 (9)** = the glass look of iOS 0.7.1 with **Haze 2.0.1** (its Glass gives blur, saturation,
  refraction and specular light on Android 13+, plus our 10 % white layer and 1-pixel bright edge), and Settings →
  Appearance (Glass / Classic, Paper, your photo, the six built-in wallpapers, a seen Focus wallpaper, Fade, Soft /
  Solid, Block opacity). CI: branch 39711694855 / 39712426448 (screenshots in glass and classic, light, dark and
  Chinese checked; fixes after the first look: prominent glass on a solid accent, frosted top bars over a photo),
  main 39713039695. APK `C:\Users\AI\Downloads\CourseTable\StudyHour-0.7.0-debug-51.apk`.
- **StudyHour 0.7.1 (10)** = 0.7.0 with **Words hidden** (the owner's call, 2026-10-22: users don't need it; the iOS
  app keeps Words). `BuildConfig.WORDS = false` (`android/app/build.gradle.kts`): four tabs, no sign-in link handling
  or Words sync, the Assistant without vocabulary tools, words suggestion, Share My Hard Words or study tools, texts
  without Words. The code, its tests and each phone's Words data stay; `true` brings it back (`android/README.md`
  "Words"). CI: branch 39715715258 (one old test tapped the Words tab) / 39716272854, main 39716727392. **APK `C:\Users\AI\Downloads\CourseTable\StudyHour-0.7.1-debug-54.apk`** — it contains
  0.7.0 and 0.6.0, so the owner can install it directly and go through both checklists below.

**Stopped (2026-11-30):** the owner said the Android version needs no more updates or maintenance. The code, the
checklists below and prompt B stay for the record; don't port iOS changes or run android.yml unless the owner asks.

## iOS 0.7.2 (waiting for the owner's device test)

Users' requests passed on by the owner on 2026-11-18 (with 0.7.1 installed), built as **0.7.2 (build 12)** on branch
`ios-0.7.2` (worktree `D:\Projects\CourseTable-ios07`); details in [`docs/design-0.7.md`](docs/design-0.7.md) §6:
1. **During class, the compact Dynamic Island**: the course name and a ring that fills up; no countdown.
2. **Before class, the compact island**: a pin in the course colour and the room (the start time without a room);
   the owner chose this over "course name + room". The expanded island and Lock Screen keep the countdown.
3. **New widgets** (the owner picked To-Dos and Focus): **To-Dos** (small/medium/large, a checkbox that ticks a to-do
   off on the Home Screen) and **Focus** (small: today's time, days in a row, Start 25 min; while running Pause/Stop).
   Their buttons are `LiveActivityIntent`s run in the app (`Shared/WidgetIntents.swift`, `TodoControl`,
   `FocusControl.start`); the app writes `planner-snapshot.json` (CourseKit `PlannerSnapshot`, 8 tests).
4. **Glass widget backgrounds**: the see-through glass of Apple's Batteries widget in the *default* Home Screen look
   isn't open to other apps. The owner chose **the system's glass only**: Home Screen → Edit → Customize → **Clear**
   (or Tinted) puts every widget on Liquid Glass; ours are tuned for it (`widgetAccentable`).
- CI: CourseKit 44366155967, iOS 44368461857 (build + unit tests), screenshots 44370009358 (compact island before and
  during) and 44382126089 (the widget gallery in the default and the Clear look; the Focus Start button was a blank
  capsule on Clear before, now bordered there). **IPA 0.7.2 (build 12)**: run 44385561713 (commit
  c0c18d6), saved as `C:\Users\AI\Downloads\CourseTable\CourseTable-0.7.2.ipa`; on `main`. Checklist below (it
  contains 0.7.1, whose device test hasn't been reported either: go through both lists).

## iOS 0.7.1 (its device test not reported yet; in 0.7.2)

The owner's 0.7.0 device test: **no issues** (2026-10-21). Then two requests, built as **0.7.1 (build 11)** on branch
`ios-0.7.1` (worktree `D:\Projects\CourseTable-ios07`):
1. **The glass look** ([`docs/design-0.7.md`](docs/design-0.7.md) §5): Today, Timetable, Focus and Words in glass
   over a wallpaper, every option button of glass, wallpapers to import or pick, the original look kept. The owner's
   recipe (blur + saturation, a 10 % white layer, a 1-pixel bright edge, refraction at the edges, large soft shapes
   behind) is Liquid Glass on iOS 26 plus our white layer and edge (`Views/Glass.swift`). The owner chose **glass as
   the default**; Settings → Appearance switches to Classic (0.7.0's paper). Six built-in wallpapers of soft shapes
   (CourseKit `SoftWallpaper`, readability tested), your photo, or a Focus wallpaper you've seen
   (`BackgroundChoice`, `Views/Backdrop.swift`, `Views/AppearanceView.swift`, which replaced Timetable Appearance).
2. **Users' report: the class Live Activity doesn't start in the background, and class reminders don't appear.**
   Cause: on iOS 26 the next 4 classes get a Live Activity scheduled ahead and, by the 0.3 rule "never both", no
   notification; when iOS doesn't start a scheduled activity, nothing comes, and the app remembered the class as
   handled, so it never tried again. The owner chose **a notification for every class again** (when Class reminders
   is on); the scheduled activity starts **silently** next to it (`Silence.wav`, one sound). A scheduled activity
   that is gone although nobody saw it is created again next time the app is open (CourseKit `ClassActivityPlan`
   `scheduled`/`seen`, the same in `android/core`; Android's behaviour is unchanged). Settings → Reminders →
   **Test in 1 Minute** schedules a pretend class: in the Simulator iOS started it by itself 60 s later with the app
   in the background (screenshots run 39634923580), so the scheduling call works; whether iOS starts real ones
   hours ahead on the owner's iPhone is what the device test shows. `docs/todos-focus-spec.md` §1 records the change.
- CI: iOS 39634905603, CourseKit 39634913626 (CourseKit 87 + 173 + 51 tests, Android core 18 activity tests
  locally). Screenshots (LookUITests in glass light/dark, Chinese dark, large text, classic light/dark, Focus
  running, Appearance, PlannerUITests): 39638343064 (attempt 2; the first stopped without running a step), then
  testAppearance 39644533138 (thicker frosting on the timetable). Before: 0.7.0's 39309546075. **IPA 0.7.1
  (build 11)**: run 39644539965 (commit ad09f09), saved as `C:\Users\AI\Downloads\CourseTable\CourseTable-0.7.1.ipa`;
  on `main`. Checklist below.

### 0.7.0

**0.7.0 (build 10), 2026-10-19: the visual pass** ([`docs/design-0.7.md`](docs/design-0.7.md)). The owner asked what
could still be improved in the app's look; the review and plan were approved with two choices: **soft pastel course
colours by default, Solid as a setting**, and **both phases in one round**. Built on branch `ios-0.7` (worktree
`D:\Projects\CourseTable-ios07`, since the main checkout is the Android session's):
- CourseKit `CourseColors` (solid ≥ 3.5:1 with white, soft ≥ 7:1 light and dark, distinct tints; shared cases
  `spec/fixtures/course-colors.json`), `PeriodSchedule.gridPosition` (the current-time line); tests on Windows.
- Warm paper background from the icon on every list (`Theme`, `.paperBackground()`); soft timetable blocks with a
  stripe, the class in progress outlined, a red now-line, word-fitting block text; Settings → Courses → Timetable
  Appearance (style, background photo, fade, block opacity; the photo in Storage); Today's Now / Next card; Focus
  plan card with presets, the rhythm folded away, full-screen mode, a haptic at phase switches; Words ring with
  streak and exam chips; AI Help privacy in three lines; the Assistant bar on glass (iOS 26); Storage's Clear
  Selected pinned.
- UI test `LookUITests` (every tab in English light/dark, Chinese dark, large text; Focus running and full screen;
  the timetable photo in both styles). Before: run 39308662887 (commit aa57bfb); after: 39309546075 (8e00f1c). CI:
  iOS 39309539606, CourseKit 39302615616 (CourseKit unchanged since). **IPA 0.7.0 (build 10)**: run 39312168978
  (commit 8f354f9), saved as `C:\Users\AI\Downloads\CourseTable\CourseTable-0.7.0.ipa`; on `main`. Checklist below.
- 0.6.1 (below): the owner went on to the design review without reporting its device test.

### 0.6.1

**0.6.1 (build 9), 2026-10-16.** The wallpapers are live: Backend deploy run 39010206400 (started by Claude with
`gh workflow run` at the owner's request; all steps green; all 30 photo links download as JPEGs without a proxy).
The owner's 0.6.0 test: the photos show, but took ~15 s and often appeared only after reopening the app. Cause,
confirmed in the Simulator (repro run 39011498293, unfixed code: the colour only, 3 s after the photo arrived; fixed: 39011531274): the photo was a List
`listRowBackground`, which isn't redrawn when the photo arrives. The network was fine (from the owner's network
without a proxy: the list 0.7–1.4 s, a photo 1.4–2.3 s, Cloudflare Singapore cache hits). Fixed on branch
`ios-0.6.1`: the card draws its own background, and one photo is downloaded ahead (Focus tab opens, after each shown
wallpaper; not in Low Data Mode) so a session starts with a photo at once (`FocusWallpaperPicker.ready` /
`prefetchCandidates`, shared cases `ahead`). CI: iOS 39011527731, CourseKit 39011534450, screenshots 39011531274. **IPA 0.6.1
(build 9)**: run 39012255211 (commit a2adf11), saved as `C:\Users\AI\Downloads\CourseTable\CourseTable-0.6.1.ipa`. Checklist below.

### What 0.6.0 brought

The owner's iOS 0.5.0 device test (the AI agent) passed with no major bugs (2026-10-16). Then the owner passed on
users' requests (after the Chinese app 不背单词), all built as **iOS 0.6.0 (build 8)**
([`docs/todos-focus-spec.md`](docs/todos-focus-spec.md) §7):
1. **A new app icon** (the owner's picture, made full-bleed: the tile's rim replaced by its surface colour).
2. **Focus wallpapers**: each session shows a random high-resolution photo (not one shown recently) behind the
   countdown, with the photographer's credit and a shuffle button; a Wallpaper switch on the Focus setup. 30
   Unsplash photos (Unsplash License; `content/wallpapers/`) cropped to 1290×2796 in the public Storage bucket
   `wallpapers`, listed in the new table `public.focus_wallpapers` (anyone reads it; no account needed).
3. **Deleting records**: swipe a Focus history session to delete it, **All Sessions** (by day, Clear History), and
   **Settings → Storage** to pick and clear focus history, completed to-dos, Assistant chats, saved AI answers, AI
   usage counts, downloaded wallpapers and other cached files.
- Code: CourseKit `FocusWallpapers.swift` + `FolderUsage.swift` (12 new tests, shared cases
  `spec/fixtures/focus-wallpapers.json`); app `Focus/WallpaperStore.swift`, `FocusView`, `Views/StorageView.swift`,
  `PlannerModel` and `AIStore` deletes; backend migrations `20261016100000/100100`, `config.toml`
  `[storage.buckets.wallpapers]`, pgTAP `04_wallpapers.test.sql`, smoke and deploy checks; `tools/make_wallpapers.py`.
- CI: backend 38939355402 (local stack: bucket seeded, 30 rows, picture served), iOS 38945143245, CourseKit
  38939889921 (Linux), screenshots 38945148761 (PlannerUITests, en + zh). **IPA 0.6.0 (build 8)**: run 38945155263
  (commit 5c3dda8), saved as
  `C:\Users\AI\Downloads\CourseTable\CourseTable-0.6.0.ipa`.
- Deploying the wallpapers: **Backend deploy** (`backend-deploy.yml`, job "Deploy to Supabase Cloud"), not
  **Backend** (`backend.yml`, the local-stack test). Without the table the app shows the plain countdown.

Handoff prompt A below picks up the owner's results.

## Status

- **Android (StudyHour / 学时)**: stages 1–6 of [`docs/android-plan.md`](docs/android-plan.md) §7 are on `main`.
  **The catch-up with iOS 0.6.0–0.7.1** ([`docs/android-port-0.6-0.7.md`](docs/android-port-0.6-0.7.md)) is
  **complete**: 0.6.0 (8) and 0.7.0 (9) built 2026-10-22. **0.7.1 (10) hides Words** (the owner's call; APK
  `StudyHour-0.7.1-debug-54.apk`, checklists below). `android/core` also has 0.7.1's `ClassActivityPlan` change (unused on Android).
  - Stage 4 (alerts, Focus, Reliable Reminders): APK 0.3.0, **tested on the phone by the owner: no issues**.
  - Stage 5: VocabKit ported to `android/core` with shared cases `spec/fixtures/vocab-*.json`.
  - Stage 6 (the Words tab): APK 0.4.0, **tested on the phone by the owner (2026-10-15): no major issues**.
  - **Users report** (second-hand, 2026-10-15; the owner hasn't seen it on their own phone) that the Atom Island (原子岛)
    on vivo/iQOO "doesn't display correctly". Phone models, OriginOS versions and the exact symptom are not known yet.
  - **0.4.1 (versionCode 5), 2026-10-15: a fix for both likely causes, not yet confirmed on a phone.** APK
    `C:\Users\AI\Downloads\CourseTable\StudyHour-0.4.1-debug-28.apk` (installs over 0.4.0). (1) *Nothing in the
    island*: Android 16 has two promotion rule sets (platform flag `ui_rich_ongoing`: must not be colorized vs must be
    colorized) and our notifications only met the not-colorized one; `LiveUpdates.build` now lets the phone's
    `hasPromotableCharacteristics()` pick. (2) *The app name instead of the countdown*: vivo/OPPO/Xiaomi islands ignore
    the chronometer, so they now get "25 min" text refreshed each minute. Settings → Reliable Reminders → Send a Test
    Live Update reports what the system did. CI: branch 38784060888 (`android-island`), main 38784460423. Details:
    `docs/android-plan.md` §8. Checklist below.
  - **Island result (owner, 2026-10-16): still nothing, on 0.4.1 and 0.5.0** (iQOO Neo 9, China OriginOS 6
    `PD2338_A_16.2.13.2.W10`). vivo's documents (dev.vivo.com.cn docs 894–896) say third-party apps reach the Atom Island
    only through vivo's own 原子通知 API, **granted by vivo per app and scene**, and only for apps already on the vivo App
    Store (email `oosyztz@vivo.com`, 7–10 working days, design review, staged launch). StudyHour (a debug APK, not on the
    store) has no such grant; plain Live Updates reach the island only on global OriginOS builds. **The owner chose
    (2026-10-16) to stop here**: no more island work and no vivo application; the standard Live Update code stays (it
    works on other brands and on global OriginOS). vivo's route would need stage 7, 软著, App 备案 and, for the AI
    features, vivo's deep-synthesis qualification. Full findings: `docs/android-plan.md` §8, the 0.4.1 entry.
  - **0.5.0 (versionCode 6), 2026-10-15: AI help and the agent, moved ahead of stage 7 at the owner's choice.** All of
    iOS 0.4/0.5's AI: AIKit ported to `android/core` (package `aikit`, tested against every shared `ai-*.json` case),
    keys encrypted with an Android Keystore key, Settings → AI Help, word help, "Why?", Long Sentences / Writing
    Feedback, Quick Add, the Assistant with the tools (cards, Undo, photos, earlier chats), Import → From a Photo (AI),
    Analyse My Progress. Text in photos: ML Kit bundled Chinese+Latin (the owner's choice: 64-bit ARM phones only; APK
    31 → 40 MB). CI: branch 38828978533 (`android-ai`), main 38829317137 (APK
    `C:\Users\AI\Downloads\CourseTable\StudyHour-0.5.0-debug-39.apk`); screenshots of every AI screen checked
    (English and Chinese).
    **Not yet tried with a real key, nor the Keystore or ML Kit on a phone**: checklist below. Code map:
    `android/README.md` "AI help and the Assistant".
- **iOS**: 0.3.1 passed the owner's device test (2026-10-11); the owner published GitHub Releases themselves (IPAs
  0.1.0–0.3.1 and the Android 0.4.0 *debug* APK renamed `StudyHour-0.3.1.apk`; every tag points at e6479e7, not the
  build commits; no LICENSE yet). Those release fixes wait for the owner's OK. `docs/v3-development-record.md` is still
  unwritten.
- **AI help** ([`docs/ai-spec.md`](docs/ai-spec.md), bring your own key), built on iOS 2026-10-12 as 0.4.0 (build 6);
  **the owner's device test with a real key passed** (2026-10-15).
- **AI agent** ([`docs/ai-agent-spec.md`](docs/ai-agent-spec.md)), built 2026-10-15 as 0.5.0 (build 7) (IPA run
  38774424881); **the owner's device test passed with no major bugs** (2026-10-16). Android has both since 0.5.0.

## iOS 0.8.1 test (owner)

0. Deploy first (when the owner says so): `gh workflow run backend-deploy.yml` (applies `20261218100000_agent_write.sql`,
   deploys agent-read, agent-todo and agent-write; its check now also wants `agent_can_write`, `activity_rls_on`).
   Install `CourseTable-0.8.1.ipa` over 0.8.0 with iloader.
1. AI Agent Access → New Token: the permission switches and Expires. Make "Muse" with Add and edit courses + Add and
   edit exams + Edit and complete to-dos, expiring in 30 days. Its row shows the chips and "Expires …".
2. On the computer (token in place of `ctk_…`):
   `curl -H "Authorization: Bearer ctk_…" "https://prkvpkxrugvbmrwxehhs.supabase.co/functions/v1/agent-read?view=timetable"`
   lists your courses with ids; `view=exams` the exams with days until each.
3. `curl -X POST -H "Authorization: Bearer ctk_…" -H 'Content-Type: application/json' -d '{"op":"update","type":"course","id":"<a course id>","fields":{"room":"TEST 101"}}' https://prkvpkxrugvbmrwxehhs.supabase.co/functions/v1/agent-write`:
   open the app: the course's room changed; Recent Changes says "Edited a course · <name> · Muse". Tap **Undo**: the
   old room comes back.
4. Add an exam the same way (`{"op":"create","type":"exam","fields":{"course_id":"…","day":"YYYY-MM-DD","start_time":"09:00","end_time":"11:00"}}`):
   it appears in Final Exams with the course's room. Add a to-do on that day titled "考试 西6102": a yellow line under
   the exam on Today and in Final Exams.
5. A delete without the Delete switch answers 403; turn it on in the token's screen and it works; Undo brings it back.
6. Close the app (don't open it), add a to-do with `agent-todo` for later today: does it arrive and notify without
   opening the app? (Background refresh: iOS decides when; it may take hours. Settings → General → Background App
   Refresh must be on.)
7. Today: the Overdue group (if you have overdue to-dos): open it, Move All to Today / Complete All / Delete All.
8. Sign out and into another account, turn on sync: it asks first.

## iOS 0.8.0 test (owner)

The backend is deployed (2026-12-18). Install `CourseTable-0.8.0.ipa` over
0.7.3 with iloader (to-dos are migrated once and keep their Highlight).
1. Words tab: signed in. Settings → **Cloud Sync** → turn on **Sync Timetable & To-Dos**: Status becomes "now" /
   "1 minute ago". In Supabase (Table Editor) `courses`, `todos`, `terms`, `period_times` have your rows.
2. Edit a course's room: within about 10 seconds the `courses` row changes. Turn on Airplane Mode, add a to-do:
   Status says "1 change to upload". Turn it off and open the app again: it uploads once (no duplicate).
3. **AI Agent Access** → New Token "Muse" → Create → Copy Token. On the computer:
   `curl -H "Authorization: Bearer ctk_…" "https://prkvpkxrugvbmrwxehhs.supabase.co/functions/v1/agent-read?view=now"`
   shows whether you're in class, the next class and the next free time, matching Today (also in an odd/even week).
   Try `view=today`, `view=week`, `view=focus&days=7`.
4. A second token with **Can add to-dos**: `curl -X POST -H "Authorization: Bearer ctk_…" -H 'Content-Type: application/json' -d '{"title":"Test from Muse","due_time":"21:00"}' https://prkvpkxrugvbmrwxehhs.supabase.co/functions/v1/agent-todo`.
   Open the app: the to-do is on Today with **From Muse**, and its notification comes at 21:00.
5. Swipe a token → Revoke: the same curl now answers 401.
6. Reinstall (or another iPhone): sign in, turn on sync: the timetable, term, period times, exams and to-dos come back.
7. Sign out on the Words tab: the timetable and to-dos stay; Cloud Sync says to sign in.

## iOS 0.7.3 test (owner)

Install `CourseTable-0.7.3.ipa` over 0.7.2 with iloader (everything stays: the to-dos' store is migrated once).
Light and dark mode.
1. **Class Live Activity** (Settings → Reminders → Test in 1 Minute, or a real class): before the start the Lock
   Screen and the long-pressed island count down ("Starts in"); once the class has started there's **no countdown**:
   the course, "Until …", the room and the progress bar, which fills up over the whole class.
2. **Final Exams**: Timetable → + → **New Exam**: pick a course (its name, colour and room fill in) or type a name;
   date, start, end, room, seat, note → Save. A glowing **Final Exams** strip appears above the days (the next exam
   and how far off it is); tap it: the list, upcoming ones glowing. In the exam's week the exam is a block on the
   grid at its own times, with the flowing "Exam" label, clearly brighter than the classes. Tap it to edit; in the
   list swipe to delete, long-press → Show in Timetable.
3. **Today** on an exam day: an Exams section above the schedule, glowing. No notification comes for exams.
4. **Highlight**: edit a course → Highlight on: its blocks glow on the timetable, and its class on Today. Edit a
   to-do → Highlight on: it glows on Today (until ticked off).
5. The glow keeps flowing smoothly while scrolling the timetable and Today; with Settings → Accessibility → Motion
   → Reduce Motion on it stands still.
6. Your earlier to-dos and courses are all still there after the update.
7. Anything off: a screenshot, light or dark, glass or classic.

## iOS 0.7.2 test (owner)

Install `CourseTable-0.7.2.ipa` over 0.7.1 with iloader (everything stays). Then open the app once (it writes the
widgets' data).
1. **Before a class** (Live Activity on): the compact Dynamic Island shows a pin in the course colour on the left and
   the room on the right (the start time if the class has no room), narrower than before. Long-press it: the
   expanded island still counts down. (Settings → Reminders → Test in 1 Minute shows it quickly.)
2. **During the class**: the compact island shows the course name and a ring filling up; no numbers.
3. **To-Dos widget** (long-press the Home Screen → Edit → Add Widget → Course Table): small, medium and large.
   Today's to-dos by time, done ones struck through, times in red once passed. Tap a circle: it's ticked off on the
   widget and in the app (with the app closed too; the to-do's reminder doesn't come). Tap it again to undo.
4. **Focus widget** (small): today's focus time and days in a row; **25 min** starts a session (its Live Activity
   appears) without changing your Focus setup; then Pause / Resume and Stop on the widget. After it ends, today's
   time grows.
5. **Glass**: Home Screen → Edit → Customize → **Clear** (or Tinted): all Course Table widgets on glass, text and
   buttons readable. In Default they keep their solid background (iOS doesn't offer the Batteries glass there).
6. Anything off: a screenshot, and whether the app had been opened since.

## iOS 0.7.1 test (owner)

Install `CourseTable-0.7.1.ipa` over 0.7.0 with iloader (everything stays). Light and dark mode, and once with a
larger text size.
1. **Glass**: Today, Timetable, Focus and Words open on the Dawn wallpaper (or on your 0.7.0 timetable photo, if
   you chose one): cards and buttons of glass (they bend the wallpaper at their edges), list rows frosted. Titles,
   section headers and the date stay easy to read.
2. **Settings → Appearance**: Glass / Classic (Classic is 0.7.0 exactly; the background then shows behind the
   timetable only). Pick each built-in wallpaper; Choose a Photo… (yours) and a Focus wallpaper you've seen; Fade
   for a photo; Soft / Solid blocks and Block opacity. Storage lists the photo as Background Photo.
3. **Today**: the Now / Next card is glass tinted in the class's colour; the day arrows and Today are glass.
4. **Timetable**: glass blocks in each course's colour, the day row and period times frosted, the now-line.
5. **Focus**: the plan card and the 25 / 50 / 90 / 2 hr chips of glass, Start Focusing; while running, Pause, Stop,
   Full Screen.
6. **Words**: the Today card, its chips and Start.
7. **Class reminders and Live Activity** (Settings → Reminders, both on): **Test in 1 Minute**, lock the iPhone
   right away: a minute later the reminder should sound and the Live Activity appear (expanded in the Dynamic
   Island) without opening the app. Then the real thing: leave the app closed overnight and see that tomorrow's first
   classes bring their reminder (one sound) and their Live Activity. If a Live Activity doesn't come but the
   reminder does, tap the reminder: the activity starts.
8. Anything off: a screenshot, the time, and whether the app had been opened since the evening before.

## Android 0.7.1 test (owner): the glass look, Words hidden

Install `C:\Users\AI\Downloads\CourseTable\StudyHour-0.7.1-debug-54.apk` over 0.5.x, 0.6.0 or 0.7.0 (everything stays,
Words progress included, just not shown; over the Countdown Island APK 0.5.1 the island goes away, as planned). It
contains 0.6.0: go through these, then the 0.6.0 list below (in Settings → Appearance → Classic, everything looks as
0.6.0 does). Light and dark mode.
1. **Glass** (the default): Today, Timetable and Focus on the Dawn wallpaper (or on your 0.6.0 timetable photo,
   if you chose one): list sections frosted, the tab bar frosted, cards and buttons of glass that bend the wallpaper at
   their edges (Android 13+; the iQOO runs 16). Titles, section headers and the date stay easy to read.
2. **Today**: the day arrows and Today are glass circles/capsules; the Now / Next card is glass tinted in the class's
   colour.
3. **Timetable**: course blocks of tinted glass; the days and period times on thicker frosting; the now-line.
4. **Focus**: the plan card of glass, the chips of glass (the chosen one in blue), Start floating in blue; while
   running, the countdown card of glass (when there's no photo yet), Pause in blue, Stop, Full Screen.
5. **No Words**: four tabs (Today, Timetable, Focus, Settings). Today → ✨ (the Assistant): no "How are my words
   going?", no Long Sentences / Writing Feedback, and ⋯ has no Share My Hard Words. Settings → Appearance, Storage and
   AI Help don't mention Words.
6. **Settings → Appearance**: Glass / Classic (Classic = 0.6.0's paper; the background then shows behind the timetable
   only); each built-in wallpaper (Dawn, Lagoon, Meadow, Lavender, Sky, Ember); Choose a Photo… and a Focus wallpaper
   you've seen; Fade for a photo (glass and classic keep their own); Soft / Solid and Block opacity. On a photo the top
   bars are frosted too. Storage lists the photo as Background Photo.
7. Smoothness: scroll Today and Focus and switch weeks on the timetable: does it stay fluid? (Each card of glass is
   drawn by the GPU; tell me if anything stutters.)
8. Anything off: a screenshot, light or dark, which background.

## Android 0.6.0 test (owner)

Part of 0.7.1 (above), except Words (step 9: 0.6.0's own APK `StudyHour-0.6.0-debug-48.apk` only); with that APK the
same, on the paper.
1. **Icon**: the new picture on the Home Screen (and in Recents). With themed icons on, a one-colour calendar, clock
   and Z.
2. **Look**: warm paper behind every screen in light mode (black in dark), white cards.
3. **Today**: during a class, the Now card in that course's colour with the time left and a progress bar; between
   classes "Next · in 25 min"; in the evening "Next · Tomorrow"; "3 to-dos left today". Tick a to-do: it bounces and
   the phone gives a short vibration.
4. **Timetable**: soft blocks with a coloured stripe; the class in progress outlined; a red line with a dot at the
   current time in today's column; long English names shrink instead of breaking. Settings → Courses → **Timetable
   Appearance**: Solid; **Choose a Photo…** (the system picker, no permission asked) → the photo behind the
   timetable; Fade and Block opacity; Remove Photo.
5. **Focus setup**: the plan card (ring, length, end time) and 25 min / 50 min / 90 min / 2 hr; Rhythm opens the
   steppers; Wallpaper switch on. **Start**: within a few seconds a photo behind the countdown (the first time needs the
   internet), "Photo by … on Unsplash" opens the photo's page, the shuffle button shows another. **Full Screen**: the
   photo edge to edge, status and navigation bars hidden, the screen stays on; the arrows go back. A short vibration
   at each switch between focus and break while the app is open. Close StudyHour from Recents and open it again: the
   same photo. The next session's photo should appear at once (downloaded ahead).
6. **History**: swipe a session left to delete it; **All Sessions** by day, Clear History (asks first).
7. Timetable Appearance now shows the Focus wallpapers you've seen: pick one for the timetable.
8. **Settings → Storage**: counts and sizes; pick some, **Clear Selected**, confirm: they go; the timetable,
   unfinished to-dos, Words and AI connections stay.
9. **Words**: the ring with today's percentage, the numbers as lines, the streak and exam chips. **Settings → AI
   Help**: privacy in three lines, What's Sent opens the full text.
10. Anything off: a screenshot and what you did.

## Android 0.5.0 AI test (owner, with a real key)

On 0.7.1 (`StudyHour-0.7.1-debug-54.apk`) steps 2, 3 and 6 don't apply (they're in the hidden Words tab); the rest is the same there.
Install `C:\Users\AI\Downloads\CourseTable\StudyHour-0.5.0-debug-39.apk` over 0.4.x (timetable, to-dos, Focus and Words stay). Keys don't come over from the iPhone: add the
connection on the phone itself (the same key works on both). Use a model that calls tools: DeepSeek
(`deepseek-v4-flash`), GLM (`glm-4.7-flash`, free) or Qwen.
1. 设置 → AI 帮助 → 添加连接: provider, key, model → **测试连接**: connected, tools work, and with a Photo Model (GLM
   `glm-4.6v-flash`, Qwen `qwen3-vl-plus`) photos work. Close StudyHour from Recents and open it again: the connection
   is still there and the key field's label says a key is saved (the Keystore works).
2. Words: a word page → the AI buttons stream an answer; open the word again: the answer is saved (no new charge). In a
   study session, a wrong choice or spelling → **为什么？**.
3. Words → AI 工具 → **长难句**: **相机** or **照片** reads the text on the phone (ML Kit, works offline) → analyse.
   **作文批改**: a paragraph → feedback.
4. A new to-do → **快速添加**: "明天高数课后交论文" → the fields fill in.
5. Today → ✨ (助手): the iOS checklist's steps 2–4 above (New To-Do card → Confirm → Undo; Change To-Do; a delete you
   Cancel; a lookup with no card; Start Focus → the Focus tab and its notification run it).
6. Words → 统计 → **分析我的进度**: lookup lines, then an analysis whose numbers match the statistics.
7. 课程表 → Import → **从照片导入（AI）**: a 教务系统 photo or screenshot → courses to check (period times too, if the
   photo shows them) → Import. Once with DeepSeek (text read on the phone), once with a photo model.
8. 助手 → photo → "把这些课加进课程表" → an Add Courses card → Review… → Import → the card counts them; Undo removes them.
9. **以前的对话**: reopen a chat, the cards keep their state. Airplane mode: a clear error and Try Again.
10. Anything odd: provider and model, what you asked, a screenshot of the card or answer. Never send the key itself.

## Android Atom Island (vivo's: closed 2026-10-16) and the Countdown Island (0.5.1, branch)

Tested by the owner on 0.4.1 and 0.5.0: nothing in the China OriginOS island, because vivo grants it per app
(see Status). The owner chose to stop; don't reopen it unless the owner asks or vivo's rules change.

Options weighed with the owner (2026-10-16): **A** keep the standard Live Update and re-test after OriginOS updates
(on `main`, no code); B apply to vivo (store listing first, not planned); C a floating countdown pill below the status
bar (悬浮窗, not planned); **D** StudyHour's own island drawn over the camera hole through an accessibility service:
**built as 0.5.1 (versionCode 7) on branch `android-island-overlay`** (2026-10-16; CI 38954791068, screenshots of the
pill, the card, the settings section and the dialog checked). APK
`C:\Users\AI\Downloads\CourseTable\StudyHour-0.5.1-debug-44.apk` (installs over 0.5.0). **Not merged into `main`
until the owner has tried it** on the iQOO Neo 9: then merge `main` into the branch (it has only docs on `main` since),
run CI, fast-forward `main`. Design: `android/README.md` ("The Countdown Island"); progress: `docs/android-plan.md`
§8 on the branch.

**Countdown Island test (owner, 0.5.1 branch APK):**
1. Settings → Reminders → Reliable Reminders → at the bottom **倒计时岛** (未开启) → read the dialog → **打开无障碍设置**
   → find 学时 / 倒计时岛 (maybe under 已下载的应用 or 已安装的服务) → turn it on. If Android says 受限制的设置: App info
   → ⋮ → 允许受限制的设置, then again. Back in StudyHour the row says 已开启.
2. **试一试：2 分钟倒计时** → go to the Home Screen: a black pill around the camera, icon on the left, "2 分钟" on the
   right, the camera hole in the middle of it. **Screenshot it** (does the hole sit centered, top and bottom?).
3. Tap the pill: a card with 测试实时更新, the time counting down to the second, and 关闭. Tap outside: it closes.
   Tap the card's text: StudyHour opens (the island hides while it's open). Tap 关闭 in the card: the test ends and
   the island goes away.
4. Focus: start a session → Home Screen: "25 分钟", a minute at a time. In the card, 暂停 → the pill says 已暂停;
   继续; 停止 ends it. Swipe the pill up: it hides, and comes back when you pause or resume.
5. A class with the live class notification: from the reminder time the pill shows the minutes to the start, then
   to the end. Turn the phone sideways in a video: no island.
6. Over a day: does the island still work after the screen was off for a while, and does 倒计时岛 stay 已开启 (some
   phones turn accessibility services off)? Does it clash with vivo's own island (music, charging)?
7. Report: the screenshots, anything odd; whether to merge it into `main`.

**Re-test after each OriginOS update** (e.g. OriginOS 7 on the iQOO Neo 9), no new APK needed: Settings → Reminders →
Reliable Reminders → **发送测试实时更新** → go to the Home Screen and look at the island; come back and screenshot the
result line under the button. If the island shows "2 分钟", the class and Focus countdowns work there too: tell
Claude the OriginOS build (设置 → 系统升级) so the docs can record it.

## Handoff prompts

> Copy the block into a new Claude Code session opened in `D:\Projects\CourseTable`. **A** follows the owner's iOS
> device test. **B** (Android) is retired since 2026-11-30 and kept only for the record.

### A. The owner's results for iOS 0.8.1 (agent permissions, undo), 0.8.0 (cloud sync, agent access), 0.7.3, 0.7.2 and 0.7.1

```
[PROJECT HANDOFF] CourseTable — the owner's device test of iOS 0.8.1 (Muse may add/edit to-dos, courses, exams per token; Recent Changes with undo; background sync; exam room warnings; Overdue) and 0.8.0 (cloud sync of the timetable and planner; AI agent access for Muse: agent-read, agent-todo), 0.7.3 (no class-end countdown, Final Exams, Highlight with the flowing glow), 0.7.2 (compact island, To-Dos and Focus widgets) and 0.7.1 (the glass look; class reminders that always come): fix what I report

## Read first
HANDOFF.md (status, the 0.8.1, 0.8.0, 0.7.3, 0.7.2 and 0.7.1 checklists, facts, gotchas), docs/design-0.8.md (§5 for 0.8.1) and docs/agent-api.md (sync and the agent API), docs/design-0.7.md (§5 the glass look, §6 widgets and the compact island, §7 exams and Highlight),
docs/todos-focus-spec.md §1 (class alerts, changed 2026-10-21) and §7, README, spec/fixtures/README.md.

## Goal
1. I tell you how the 0.8.1, 0.8.0, 0.7.3, 0.7.2 and 0.7.1 checklists went (Muse's calls too) (light, dark, large text; Test in 1 Minute; real
   classes overnight; exams and Highlight; the widgets in Default and Clear) with screenshots. Fix what I report: logic in CourseKit with tests first (CourseColors and SoftWallpaper readability
   stay tested; ClassActivityPlan also in android/core), then the app; compare LookUITests screenshots before and
   after every UI change.
2. Bump to 0.8.2 (build 16) if anything changed, build the IPA, save it to C:\Users\AI\Downloads\CourseTable\, give
   me a short checklist for what changed.

## Decided with me — don't reverse; ask if unsure
The glass look by default (Liquid Glass on iOS 26 + a 10 % white layer + a 1-pixel bright edge, frosted list
rows), Classic (0.7.0's warm paper) one switch away; built-in soft-shape wallpapers, your photo or a Focus
wallpaper. Every class gets its reminder notification; a scheduled Live Activity starts silently next to it.
The compact island: pin + room before a class, course name + ring during it (no countdown there). Widgets:
Class Schedule, To-Dos (checkbox runs in the app) and Focus (25 min Start); glass only from the system's
Clear/Tinted Home Screen, no wallpaper-screenshot trick.
No countdown to the end of class in the Live Activity (progress bar only); "Starts in" before class stays.
Final exams: listed and drawn like courses but standing out (the flowing Siri-style glow), no exam notifications.
Highlight for courses and to-dos uses the same glow. Android (StudyHour) is no longer maintained: iOS only.
Cloud sync (0.8.0): off until turned on per account, the phone is the source of truth, newest edit wins by edited_at,
soft deletes, signing out keeps local data. Muse uses tokens (option A of the request); since 0.8.1 each token has
permissions the owner switches on (add/edit to-dos, courses with term and periods, exams; delete separately, off by
default), may expire, and every agent change is logged and undoable in Recent Changes; no service-role key in the
functions; deploying the backend only when I say so.
Soft pastel course blocks by default, Solid as a setting; the accent colour unchanged. Wallpapers come from Supabase
(table focus_wallpapers + public bucket wallpapers). Storage never clears the timetable, unfinished to-dos, Words
progress or AI connections. Everything in docs/ai-spec.md §1 and
docs/ai-agent-spec.md §2 still holds. Swift + SwiftUI only; logic in CourseKit with tests that run on Windows
(`swift test` in CourseKit/); the app compiles on GitHub Actions only. Never put a real API key, token or password in
code, tests, CI or chat.

## How to work
The main checkout D:\Projects\CourseTable may be on the Android session's branch: work in a git worktree from main.
Iterate on a branch: push, `gh workflow run ios.yml --ref <branch>`, then screenshots.yml with
only=CourseTableUITests/LookUITests (plus the test classes of what you touched; the whole suite no longer fits the
job's 40 minutes); download the screenshots and look at them; when green, fast-forward main. Backend changes:
backend.yml on the branch first, then backend-deploy.yml (gh workflow run, when I say so). Use the Write/Edit tools
(or Python scripts written with Write) for code, never Python with backslashes through a bash heredoc. Short report
at the end with run links.
```

### B. Android: the owner's results of StudyHour 0.7.1 (and 0.6.0), then what's still open

```
[PROJECT HANDOFF] CourseTable — Android (StudyHour): fix what I report from 0.7.1 (the glass look, Words hidden) and 0.6.0; then the Countdown Island, the 0.5.0 AI test, stage 7

## Read first
HANDOFF.md (status, the 0.7.1 and 0.6.0 checklists, facts, gotchas), docs/android-port-0.6-0.7.md (§3 my answers,
§4 progress), docs/android-plan.md (§1 decisions, §7 stages, §8 progress), android/README.md ("The look, Focus
wallpapers and Storage"), docs/design-0.7.md (§5 the glass look), spec/fixtures/README.md.

## Goal
1. I tell you how the 0.7.1 checklist (glass, no Words) and the 0.6.0 one went, with screenshots. Fix what I report: logic in
   android/core with tests first (shared fixtures updated with iOS when a rule changes), then the app; screenshots
   before and after every UI change (glass and classic, light and dark, English and Chinese).
2. Bump the version (0.7.2, versionCode 11) if anything changed, build the APK on main, save it to
   C:\Users\AI\Downloads\CourseTable\, give me a short checklist for what changed.
3. Then, as I report: the Countdown Island (branch android-island-overlay, HANDOFF "Countdown Island test"; merge
   main into it first), the 0.5.0 AI test, and stage 7 (a signed release APK: ask me first about the release keystore,
   version and notes).

## Decided with me — don't reverse; ask if unsure
Haze for the glass, glass as the default, Classic (the 0.6.0 paper) one switch away; prominent glass on a solid
accent. Words is hidden on Android (BuildConfig.WORDS = false, 2026-10-22: users don't need it): don't bring it back
or remove its code unless I ask; the iOS app keeps Words. Everything in docs/android-plan.md §1 (native Kotlin + Compose, core port, the same Supabase project and
schema unchanged, supabase-kt, APK, StudyHour/学时 on Android only). iOS is the reference and stays unchanged. iOS
0.7.1's class-alert change is not ported (Android posts its own live notification on time). Storage never clears the
timetable, unfinished to-dos, Words progress or AI connections. vivo's own Atom Island stays closed. Keep the repo
secret ANDROID_DEBUG_KEYSTORE; don't create or change secrets without asking. No Android Studio/SDK on this PC: the
app builds on CI only. AI: everything in docs/ai-spec.md §1 and docs/ai-agent-spec.md §2. Never put a real API key,
token or password in code, tests, CI or chat.

## How to work
Work on a branch from main; main is checked out in D:\Projects\CourseTable (the iOS worktree
D:\Projects\CourseTable-ios07 is the iOS session's). Logic in android/core with tests first (./gradlew :core:test,
with the proxy flags in HANDOFF's gotchas); the app stays thin. Iterate on the branch: push, `gh workflow run
android.yml --ref <branch>`, download the screenshots and look at them, fix, repeat; when green, fast-forward main and
push (main builds the APK). Strings: same English as iOS, `python tools/xcstrings_to_android.py` for Chinese. Use the
Write/Edit tools for code (or Python scripts written with Write), never Python with backslashes through a bash heredoc.
Short report at the end of each step with run links.
```

## Facts and constraints

- Versions (checked 2026-10-09/11): Kotlin 2.4.21, AGP 9.4.1 (built-in Kotlin: no kotlin-android plugin), Gradle 9.8.1,
  compileSdk/targetSdk 37 (Android 17 stable), minSdk 26, Compose BOM 2026.09.00 (material3 1.4.0, ui 1.12.1), KSP
  2.3.12, Room 2.8.5, Lifecycle 2.11.0, Glance 1.2.0, core-ktx 1.19.1, Media3 1.11.1, kotlinx-serialization 1.11.0,
  kotlinx-coroutines 1.11, supabase-kt 3.8.0 (BOM; auth-kt + postgrest-kt), Ktor 3.5.1 (OkHttp engine), Robolectric
  4.17, Roborazzi 1.76.0, Espresso pinned 3.7.0. GitHub Actions: checkout v7, setup-java v6 (Temurin 21),
  gradle/actions v6, upload-artifact v7. `ubuntu-latest` moves to Ubuntu 26 from 2026-10-19.
- Layout: `android/core` — packages `io.github.hilbert0619.coursekit` and `…vocabkit` (with `vocabkit.backend`:
  `VocabBackend` interface, row types, `DemoBackend`/`VocabDemo`; `vocabkit.store`: `VocabApp`, `SyncEngine`,
  `VocabModel`, `VocabStore`/`InMemoryVocabStore`), 434 tests incl. shared fixtures (and `aikit`; since 0.6
  `CourseColors`, `FocusWallpapers`, `FolderUsage`, `Backgrounds`). `android/app` packages `data`
  (Room `AppDatabase` v1), `alerts`, `focus`, `words` (`SupabaseBackend` with the URL + publishable key, Room
  `VocabDatabase` v1 → `vocabulary.db`, `RoomVocabStore`, `Pronunciation`), `ui` (… `words`: `WordsTab` +
  `WordsController`/`LocalWordsController`, sign-in, study session, word/search/list screens, books + import,
  settings, statistics), `widget`, `appearance` (Settings → Appearance, the background photo),
  `focus/WallpaperStore.kt` (Focus wallpapers). Room schema JSON for both databases in `app/schemas/`: bump the
  version and add a migration for any change.
- App tests (`app/src/test`): `AlertPlannerTest` (plain JVM), `FocusEngineTest`, `RepositoryTest`, `VocabRoomTest`
  (Robolectric), `ScreenshotTests` (41 screens: glass by default, classic and other wallpapers too, a drawn
  `DemoWallpaper`, the launcher icon),
  `WordsScreenshotTests` (13 Words screens with `DemoBackend` + `InMemoryVocabStore` at a fixed clock).
- Strings: English in `app/src/main/res/values/strings.xml` (same English as iOS where possible);
  `python tools/xcstrings_to_android.py` generates `values-zh-rCN` (703 strings) from `Shared/Localizable.xcstrings` +
  `android/strings-zh.json`; CI runs it with `--check`.
- Shared test cases: `spec/fixtures/` (README there). A logic change goes into CourseKit/VocabKit *and*
  `android/core`, with the fixtures updated.
- CI `android.yml`: on push to main (paths android/**, spec/**, content/**, CourseTable/Sounds/**, the strings tool)
  and `workflow_dispatch`; runs the strings check, `:core:test :app:recordRoborazziDebug :app:assembleDebug`; artifacts
  StudyHour-debug-apk, StudyHour-screenshots, StudyHour-room-schema, StudyHour-test-reports (on failure). ~4–8 min.
- Supabase: project prkvpkxrugvbmrwxehhs; Site URL = `io.github.hilbert0619.coursetable://auth-callback` (both apps
  use it); built-in email (team addresses only, a few an hour); the 6-digit-code templates in
  `supabase/remote-auth-code-emails.json` wait for a custom SMTP sender. Never put secret keys, DB passwords, tokens or
  keystore passwords in chat or code.
- Release signing (stage 7): the owner decides how the release keystore is made and kept; switching from the debug
  key to it needs one uninstall on the phone (data can move by CSV export).

## Gotchas learned

- 0.8.1: `supabase db lint --fail-on warning` (plpgsql_check) flags helpers marked IMMUTABLE that RAISE or cast
  (use STABLE), a declared variable a FOR loop also declares, and `text[] := '{}'` (write `'{}'::text[]`). In Chinese
  "撤销" is both Revoke and Undo: UI tests tell the confirmations apart by "撤销 " (Revoke + name) vs "撤销：" (Undo).
  A Postgres write the stamp trigger drops leaves `RETURNING … INTO` fields null: agent_apply_one turns that into 409.
  A dry run is a sub-block that raises a private SQLSTATE (CT000) after the writes; plpgsql variables keep the results.

- 0.8.0: an `.accessibilityIdentifier` on a row's stack is given to every text inside it, so a UI test can't find a
  child by its own identifier: look it up by its label. A `Toggle` in a Form on iOS 26 only flips when the tap lands
  on the switch itself (`coordinate(withNormalizedOffset: (0.93, 0.5))`), not the row's middle.
- 0.8.0: a PostgREST bulk upsert takes its columns from the body, so a row must send nulls explicitly (CloudTodo /
  CloudExam encode `null`, CloudRow always sends `deleted_at`). A soft delete is an UPDATE (`markDeleted`), not an
  upsert: an INSERT … ON CONFLICT checks NOT NULL columns before it finds the conflict.
- 0.8.0: Docker isn't running on this PC and npm's registry was unreachable: Deno and type checks run in backend.yml.
  `node` 24 runs the agenda tests locally through a small Deno.test shim (type stripping).

- Local Gradle: there is no global Gradle. Use `android/gradlew` (it downloads Gradle 9.8.1 into `~/.gradle`) and pass
  the proxy as Gradle args, not `GRADLE_OPTS`:
  `./gradlew -Dhttps.proxyHost=127.0.0.1 -Dhttps.proxyPort=7892 -Dhttp.proxyHost=127.0.0.1 -Dhttp.proxyPort=7892 :core:test`
  (only `:core` builds here). TLS hiccups to dl.google.com / raw.githubusercontent.com happen: retry.
  `google()` is limited to androidx/com.android/com.google groups in `settings.gradle.kts`.
- A local Gradle build that hangs leaves daemons holding `core/build/kotlin`: run `./gradlew --stop`, stop leftover
  `KotlinCompileDaemon` java processes, delete `android/core/build/kotlin`, and build with `--console=plain`.
  `swift test` in `CourseKit/` takes ~20 s here.
- When the home Wi-Fi drops, every TLS handshake fails (GitHub through Clash and direct sites alike): wait and retry.
- Robolectric on JDK 21 needs `--add-exports=java.base/jdk.internal.access=ALL-UNNAMED` and
  `--add-opens=java.base/java.io=ALL-UNNAMED` (set in `app/build.gradle.kts`). In Robolectric, POST_NOTIFICATIONS is
  not granted and `canScheduleExactAlarms()` is false unless a test sets them (`ScreenshotTests.allowEverything`).
- supabase-kt: `parseFragmentAndImportSession` is `@SupabaseInternal`; `SupabaseBackend` parses the link's fragment
  itself (`fragmentParameters`), checks the token with `retrieveUser` and calls `importSession`. The stored session is
  restored offline with `sessionManager.loadSessionOrNull()`. Errors map to `VocabAuthError` codes as on iOS.
- Words times: created at millisecond precision; Room keeps epoch microseconds (the server's precision).
- Compose draws a tab with no width in text fields: import fields use `TabsAsSpaces`. `DateUtils` says
  "0 minutes ago" under a minute: the sync row says "Synced just now".
- Material Symbols drawables carry `android:tint="?attr/colorControlNormal"`: remove it after downloading and put the
  `>` back where it ended the tag (check every drawable parses).
- Android 16 APIs behind feature flags may be missing from the SDK stubs: use the action string.
- Live Updates: `hasPromotableCharacteristics()` has two rule sets (flag `ui_rich_ongoing`, see AOSP
  `android16-qpr2-release` Notification.java): not colorized vs colorized, so never hard-code either.
  `canPostPromotedNotifications()` is a diagnostic, not a gate. vivo/OPPO/Xiaomi islands ignore the chronometer and
  hide while the app is in front. Device findings: github.com/tigerduck-app/android-dynamic-island-test.
- Don't name a Kotlin property `java` (it shadows the `java.time` package); Glance `defaultWeight()` is scoped to
  Row/Column (no import).
- Room ordering uses `createdAt`; `Repository.now()` hands out strictly increasing stamps.
- `SwipeToDismissBox` rows are keyed (`key(id)`), so a deleted row's swipe state doesn't move to the next one.
- Bash heredocs with quotes and `\'` broke once: write helper scripts with the Write tool, run them with python.
  Python through a heredoc also turns `\n` in Kotlin strings into real line breaks (broke three files in the AI work):
  change code containing backslashes with the Edit/Write tools only.
- AI on Android: ML Kit's `libmlkit_google_ocr_pipeline.so` for all ABIs made the APK 76 MB; `packaging` excludes all
  but arm64-v8a and `useLegacyPackaging = true` compresses native libraries (40 MB). Kotlin `data object` makes its own
  `readResolve`: don't write one. A test fake's `var goal` clashes with `override fun setGoal` (JVM signature).
  Compose screenshots with two scrollables need `onAllNodes(hasScrollAction()).onFirst()`. The saved-key hint is in
  the key field's label, which always shows (as a placeholder it didn't).
- Auto mode once blocked plain reads right after a secret was written (`gh secret set`); ask before secret changes.
- Gotchas from Android 0.7 (Haze 2.0.1): its API changed from 1.x (`hazeBlur`/`hazeGlass` with
  `HazeInput.Sources(state)`, styles as builders: `GlassStyle.regular.then { shape(…); tint(…) }`); `haze-glass` is
  `@ExperimentalHazeApi`; the sources jars on Maven Central (`…-android-2.0.1-sources.jar`) show the real API. A
  Compose Dialog inherits composition locals: glass must not cross into it (`PaperScope`). Material's dark `primary`
  is light lavender: prominent glass uses the light accent in both modes. In a style builder, name the captured values
  differently from the builder's functions (`shape(glassShape)`).
- Gotchas from Android 0.6: no Pillow/numpy here; images are made with .NET System.Drawing from PowerShell
  (`tools/make_android_icon.ps1`, run as a script block). In PowerShell, `New-Object T(a * b, c)` parses the comma
  first: compute arguments into variables; a `[string]` parameter turns a later assignment of the same name into a
  string. A Compose `Dialog` is its own window, so Roborazzi's `onRoot()` doesn't capture it: screenshot its content
  composable (`FullScreenFocusContent`). Two Kotlin functions differing only in return nullability clash (JVM
  signature). Screens that need app-wide state read it from composition locals (`LocalAppearance`,
  `LocalWallpapers`) so tests pass stand-ins.

## Environment notes (Windows 11, no Mac)

- Installed: Swift 6.4 (`swift test` in `CourseKit/` works), JDK 25, Git, gh (signed in as Hilbert0619), Node,
  Python 3.10 (default python; don't install into it). Not installed: Android Studio, Android SDK.
- GitHub needs Clash: `git -c http.proxy=http://127.0.0.1:7892 push`, `HTTPS_PROXY=http://127.0.0.1:7892` for gh/curl,
  per command only. On 2026-11-30 nothing listened on 7892 (Clash was on 7896) and GitHub worked directly: try without
  the proxy first; the API sometimes answers `EOF`, so wait loops retry. In Git Bash, gh is at `/c/Program Files/GitHub CLI/gh.exe`.
- Never round-trip UTF-8 files through PowerShell 5.1; write helper scripts with the Write tool and run them with python.
- Commit email for this repo is set per repo (253035987+Hilbert0619@users.noreply.github.com).

## The iOS app (change it only when I ask)

- Swift 6 + SwiftUI + SwiftData + WidgetKit + ActivityKit, iOS 17+. Tabs: Today, Timetable, Focus, Words, Settings.
- AI code: `CourseKit/Sources/AIKit` (presets with tools/photos flags, requests, SSE parser, stream decoding with tool
  calls, errors, prompts, TodoDraft, MarkdownBlock, SentenceWords; the agent: JSONValue, AITool, AIAgentSession,
  AppTools, TimetablePhoto; 51 test groups) and `CourseTable/AI` (AIStore with Keychain keys, usage, saved answers and
  chats with cards; AITransport with `DemoAITransport` for `-aiDemo`, scripted tool calls; AIRun with a generation
  token; AgentRun + AgentContext; settings, word help, study tools, TextScanner, TimetablePhotoReader, AssistantView).
  UI tests `CourseTableUITests/AIUITests.swift`, `AgentUITests.swift` (`-aiDemoPhoto` gives a drawn sample timetable).
- Agent gotchas: Anthropic thinking blocks are bound to the conversation prefix (edited or trimmed history → 400 on
  new accounts), so they live only within a turn and are never saved; DeepSeek needs every earlier
  `reasoning_content` back once tools are on (400 otherwise); the iOS workflow now also runs on `CourseKit/Sources/AIKit/**`.
- Wallpapers and Storage (0.6): `CourseKit/Sources/CourseKit/FocusWallpapers.swift` (rows, candidates, the card's
  crop around `focus_y`, cache limits) and `FolderUsage.swift`; `CourseTable/Focus/WallpaperStore.swift` (list in
  `Caches/Wallpapers/catalog.json`, refreshed after 12 h; pictures `<id>.jpg` there; UI tests draw `DemoWallpaper` and
  never use the network); `Views/StorageView.swift`. The wallpaper list is a plain URLSession GET with the publishable
  key in `apikey` (no Supabase SDK, no account). UI test `PlannerUITests.testWallpaperHistoryAndStorage`.
  CourseKit code using CGSize/CGRect needs `import CoreGraphics` on Apple platforms (Windows' Foundation has them).
- Gotchas from the 0.6 work: a List `.listRowBackground` isn't redrawn when what it shows changes (the 0.6.0
  wallpaper appeared only after reopening the app): draw changing backgrounds inside the row (zero row insets, clear
  row background); UI tests should make async content arrive late, as on a phone. `gh workflow run
  backend-deploy.yml` went through when the owner asked for it (2026-10-16). `supabase start` already seeds `[storage.buckets]`; a second `seed buckets` asks before
  overwriting the bucket's settings (`--yes`). Unsplash's site refuses scripts (403); its image CDN
  (images.unsplash.com, reachable from China without the proxy) doesn't, so `make_wallpapers.py` only uses the CDN.
- Gotchas from the 0.7 work: the whole UI-test suite plus LookUITests no longer fits screenshots.yml's 40 minutes
  (it gets cut off and saves nothing): pass `only=`. A second screenshots run on the same branch cancels the first
  (concurrency group): run a "before" on another branch. `XCUIDevice.shared.appearance = .dark` didn't take on CI:
  the app reads `-uiColorScheme dark` in UI tests. In a List, `Label` keeps a wide icon column: use an HStack for
  inline chips. A colour `.background` reaches into the safe area unless `ignoresSafeAreaEdges: []`. Designing
  colours: `CourseColors` values come from `tools/course_colors.py` (OKLCH); keep the contrast and distinctness
  tests green.
- Gotchas from the 0.7.1 work: `.blur(radius:opaque: true)` + `.drawingGroup()` drew the wallpaper's shapes sharp
  with black where the base should be (iOS 26 Simulator): the wallpapers are elliptical gradients now. A list
  section can't be one glass shape: rows get `listRowBackground(FrostedFill())`, cards draw their own glass with zero
  row insets. Several buttons in one list row: keep them borderless and put the glass on the label (other styles
  make the row tap them all). `-appStyle classic` picks the look in UI tests (a launch argument with the setting's
  own key would hide changes made in the app). In the Simulator a scheduled Live Activity (`request(…start:)`)
  started on time with the app in the background. A screenshots job once stopped after 15 minutes without running a
  step (a runner hiccup): `gh run rerun`. LookUITests now takes ~16 minutes.
- Gotchas from the 0.7.2 work: widgets are seen in `WidgetUITests` through the Home Screen's widget gallery (one
  horizontal page per size of every kind; sample content from `isPreview`), and Edit → Customize → Clear switches the
  Simulator to the glass look. CI builds are unsigned, so there's no App Group: placed widgets ask to open the app.
  On Clear/Tinted (accented rendering) a `.borderedProminent` button's fill and label are tinted alike: use
  `.bordered` there (`PrimaryWidgetButton`). A widget button that must act in the app is a `LiveActivityIntent`
  (iOS runs it in the app's process). A `Text(cond ? "a" : "b")` is a String, not localized: write
  `cond ? Text("a") : Text("b")`.
- Gotchas from the 0.7.3 work: VocabKit already has an `ExamCountdown` type (the Words exam date), so CourseKit's
  exam distance is `ExamDistance` (a same-named public type in two modules broke AIKit's build). A versioned SwiftData
  schema change needs a full copy of the models in `PlannerSchemaV2` plus a `.lightweight` stage; the unversioned
  timetable store only ever gets new models or attributes with defaults. `ExamStoreTests` writes 0.7.2-shaped stores to
  a temporary folder and opens them with the new code. Course-only flags live on `CourseRecord` (not CourseKit
  `Course`, whose JSON the widget snapshot and fixtures share) and reach views through `\.highlightedCourses`.
- iOS release: bump MARKETING_VERSION/CURRENT_PROJECT_VERSION (16 places in project.pbxproj; 0.7.3 / 13 now),
  `gh workflow run ipa.yml`, download to `C:\Users\AI\Downloads\CourseTable\CourseTable-<version>.ipa`, installed
  with iloader.
- Gotchas from the AI work: List rows off screen aren't in the XCUITest tree (scroll first; the first cell can be a
  section header, so tap rows by identifier); a sheet's `.task` can run twice; `@AppStorage` drafts survive between
  UI-test launches (`AIStore.makeForLaunch` clears them); PowerShell's execution policy blocks `.ps1` scripts (CI
  waits use a bash loop calling gh).
- Loose ends (when I ask): `docs/v3-development-record.md` (and v0.4/v0.5 records); the release fixes (debug APK in the
  public release, tags at the wrong commit, no LICENSE, no third-party notices); later Words items and the timetable
  backlog (long words in grid blocks, dark-mode screenshots, "All weeks" view, per-course reminder mute, school
  import, multiple terms).

## How I like to work

- Communicate in English. I give goals; do as much as you can and keep my manual steps minimal.
- Short report at the end of each stage, with run links. Verify for real (tests/CI/screenshots), don't trust
  "should work".
- Don't bypass security mechanisms; if something needs my approval or sign-in, say exactly what to do.
- "Complete the handover" means: finish the docs so a new session starts the next thing; don't start it.
