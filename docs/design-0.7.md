# CourseTable 0.7 — visual design

Decided with the owner on 2026-10-19, after the 0.6.1 device test. The owner asked what could still be improved
in the app's look; the review found no visual identity of its own, loud and hard-to-read course blocks, a plain
Today list, no sense of "now" on the timetable, a dense Focus setup, a plain Words home and a few rough edges.
The owner chose: **soft pastel course colours by default, Solid as a setting**, and **both phases in one round**.

## 1. Tokens (`CourseTable/Views/Theme.swift`)

| Token | Light | Dark | Where |
|---|---|---|---|
| `Theme.paper` | warm paper `#F4F2EE` (the icon's tile) | black (system) | behind every list (`.paperBackground()`) and the timetable |
| `Theme.card` | system grouped row (white) | system grouped row | cards on the paper |
| `Theme.ink` | graphite `#2B2E33` (the icon's Z) | `#ECECEF` | reserved for hero titles |
| Accent | the asset catalog's AccentColor, unchanged | | measured 4.46:1 on white: kept, not worth shifting the brand colour |
| `Theme.cardRadius` | 26 pt on iOS 26, 10 before | | cards that draw their own background match the system rows |

**Rule:** a card whose content changes (the Focus photo, Today's Now/Next card) draws its own background inside
the row (zero row insets, clear row background, `clipShape` with `Theme.cardRadius`). A List
`.listRowBackground` isn't redrawn when what it shows changes; that was the 0.6.0 wallpaper bug.

## 2. Course colours (`CourseKit/Sources/CourseKit/CourseColors.swift`)

The ten hues keep their order (`colorIndex`), so courses keep their colour. The values come from
`tools/course_colors.py` (OKLCH; it also draws a sample sheet and prints the contrasts). Each has:
- **solid**: the hue darkened in OKLCH until white text reaches 3.5:1. Orange (was 2.59:1), mustard (2.79), green
  (3.14), teal (3.47) and pink (3.50) got darker; the rest were already there. Also each course's stripe and dot
  colour, in the widget and the Live Activities too.
- **soft (light)**: a pale tint (OKLCH L 0.925) with dark same-hue text (L 0.40), at least 7.2:1.
- **soft (dark)**: a deep tint (L 0.32) with light same-hue text (L 0.88), at least 8.8:1.

Blue and indigo's pale tints came out nearly identical (and then indigo and purple), so their soft fills are
nudged apart in hue (blue towards sky blue, indigo slightly towards blue): every pair of soft fills now differs by
at least 0.058 on some channel. The tests check the values against `spec/fixtures/course-colors.json`, every
contrast, and the distinctness (0.05); the fixture is for a later Android port.

## 3. Screens

- **Today**: the date in a light row (no card), then a **Now / Next card** tinted in that course's soft colour: the
  class in progress (time left, progress bar, times, room) or the next one ("in 25 min", "Tomorrow", a weekday),
  and the to-dos still open today. The old "Next class" section is folded into it.
- **Timetable**: soft blocks with a 3 pt stripe in the course colour (solid blocks as before, but readable); the
  class in progress outlined and lifted; a red current-time line with a dot in today's column
  (`PeriodSchedule.gridPosition`: through a period's row in proportion, on the line between periods during a
  break, none outside the day); block text follows Dynamic Type up to 14 / 12 pt.
- **Timetable Appearance** (Settings → Courses): block style Soft / Solid with a live preview; a background photo
  (your own via the system photo picker, no permission needed, or one of the downloaded Focus wallpapers),
  downscaled to 2400 px and kept in Application Support; Fade (the paper colour over it) and Block opacity. The
  photo is listed in Settings → Storage.
- **Focus setup**: a plan card (a ring with each focus block and break to scale, the length, when it ends) with
  preset lengths 25 / 50 / 90 min / 2 hr; the Pomodoro steppers folded into a **Rhythm** row ("25 · 5 · 15"); the
  list fades out under the Start button.
- **Focus running**: a **full-screen** button (the photo edge to edge, the countdown at 92 pt, Pause; the screen
  stays on; it closes by itself when the session ends); a haptic tap at each switch between focus and break.
- **Words home**: today's ring (percentage, a check mark when done), the three numbers as lines, and chips for the
  study streak and the days to the exam.
- **AI Help**: privacy in three lines (straight to your provider; key in the Keychain; nothing changes without
  Confirm), the full text one tap away ("What's Sent").
- **Assistant**: the message bar on Liquid Glass on iOS 26.
- **To-dos**: a bounce and a success haptic when ticked off.

## 4. Testing

`CourseTableUITests/LookUITests.swift` takes every tab in English light and dark, Chinese dark and large text,
the running Focus card and full screen in dark, and the timetable with a photo in both block styles. The
2026-10-19 baseline run (before the changes) is screenshots run 39299710426. UI tests reset the appearance
settings at launch (`@AppStorage` survives between launches) and use the drawn demo picture
(`-timetableBackgroundDemo`), never the network.

## 5. The glass look (0.7.1)

Asked for by the owner on 2026-10-21 after the 0.7.0 device test: Today, Timetable, Focus and Words in transparent
glass over a wallpaper, every option button of glass, wallpapers to import or pick, the original look kept as a
choice. Their recipe: (1) blur what's behind and raise its saturation so the glass isn't grey, (2) a 10 % white
layer, (3) a 1-pixel bright edge for the glass's thickness, (4) refraction at the edges, (5) large soft shapes as
the background so text stays readable. The owner chose **glass as the default**; Classic is 0.7.0's paper.

| Piece | Where | What |
|---|---|---|
| Look | `Views/Glass.swift` `AppStyle`, `appearance.style` | Glass (default) or Classic; Settings → Appearance |
| Glass card | `glassCard(tint:)`, `glassCapsule`, `surface(_:tint:)` | iOS 26: Liquid Glass (`glassEffect`: blur, colour, rim, refraction) + the 10 % white layer + a 1/`displayScale` gradient edge (bright top left). Before 26: `.ultraThinMaterial`, the tint, the white layer, the edge and a soft glow inside the rim for the refraction |
| Rows | `glassRows`, `FrostedFill` | List sections can't be one glass shape, so their rows are frosted: the material and the white layer |
| Buttons | `glassButtonStyle` | `.glass` / `.glassProminent` on iOS 26, bordered before. Buttons in list rows with several of them stay borderless with glass on the label (other styles make the row tap them all) |
| Wallpapers | CourseKit `SoftWallpaper`, `Views/Backdrop.swift` | Six built-in wallpapers (Dawn, Lagoon, Meadow, Lavender, Sky, Ember): four large ellipses on a base, each drawn as an elliptical gradient that fades like a blur of 16 % of the width (a real opaque blur in a drawing group came out black and sharp on iOS 26), pale in light mode and deep in dark mode. `BackgroundTests.readability`: black/white text 10:1, the system's secondary text and the accent 3:1 on every colour |
| Background | CourseKit `BackgroundChoice`, `appearance.background` | Paper, a wallpaper, or the photo (your own or a Focus wallpaper, in the 0.7.0 file `TimetableBackground.jpg`). Before any choice: the 0.7.0 photo if there is one, else Dawn (glass) or the paper (classic). Classic shows it behind the timetable only |

Screens in glass: Today's Now/Next card is glass tinted with the course's soft colour, the day arrows and Today are
glass circles/capsules; the timetable's day row and period times are frosted and the course blocks are glass
tinted with their colour (soft 75 %, solid 95 % of Block opacity); Focus's plan card, preset chips (the chosen one
accent-tinted), Start, Pause, Stop and Full Screen are glass, and the countdown card is glass without a photo;
Words' Today card, its chips and Start are glass. Pushed screens, sheets and Settings keep the paper.
`LookUITests` also runs the classic look in light and dark, and `testAppearance` goes through a photo, Lagoon with
solid blocks, and Classic on Lagoon.

## 6. Widgets and the compact island (0.7.2)

Users' requests passed on by the owner on 2026-11-18, after 0.7.1:

1. **During class, the compact Dynamic Island** shows the course name and a ring that fills up through the class.
   The countdown is gone (`ClassActivityWidget` `compactTrailing`, the same ring as the minimal view).
2. **Before class**, the countdown took too much room: the compact island shows a pin in the course colour and
   the room (the start time if the class has no room). The owner chose this narrowest layout over "course name + room".
   The expanded island and the Lock Screen keep the countdown and the progress bar.
3. **More widgets** (the owner picked two of four ideas: Configurable schedule and Week timetable not taken):
   - **To-Dos** (small, medium, large): today's to-dos, unfinished ones by time, those without a time next, done
     ones last; overdue times in red, a dot in the course colour for "after class". The checkbox ticks a to-do
     off on the Home Screen: `ToggleTodoIntent` is a `LiveActivityIntent`, so iOS runs it in the app (launched in
     the background if needed, like the focus Live Activity's buttons), where `TodoControl` saves it and removes
     its pending reminder.
   - **Focus** (small): today's focus time and the days in a row (a day counts with ≥ 1 minute), and a **25 min**
     Start (`StartFocusIntent`: a session of 25 minutes without changing the Focus setup, with its Live
     Activity). While a session runs: the phase, the time left in it, Pause / Resume and Stop.
   - Data: the app writes `planner-snapshot.json` (CourseKit `PlannerSnapshot`: to-dos from yesterday on, focus
     seconds per day for 400 days, the session in progress) next to the timetable snapshot whenever the to-dos,
     the focus history or the session change, and reloads those two widgets. The lists, the streak and the
     timelines (each to-do's time, each switch between focus and break, midnight) are CourseKit logic with
     tests (`PlannerSnapshotTests`).
4. **Glass widget backgrounds**: in iOS 26's default Home Screen look, the see-through glass of Apple's own widgets
   (Batteries) isn't available to other apps: a widget's background stays solid there (Apple's forums: the system
   decides; a widget in full colour can't show the wallpaper). The owner chose **the system's glass only**: with
   the Home Screen set to **Clear** or **Tinted** (long-press the Home Screen → Edit → Customize), iOS draws every
   widget, ours included, on Liquid Glass. The widgets are tuned for that (`widgetAccentable` on the course
   colours, headings and the main buttons, so they stand out in the tint). Not taken: matching the wallpaper with
   a screenshot of the Home Screen, or imitation glass.

`WidgetUITests` takes the widget gallery in the Simulator (sample content; CI builds have no App Group, so placed
widgets ask to open the app); `LiveActivityUITests` shows the compact island before and during a class.


## 7. No class-end countdown, Final Exams, Highlight (0.7.3)

The owner's requests of 2026-11-30, with their answers:

1. **No countdown to the end of class** anywhere in the class Live Activity: the Lock Screen and the expanded
   island show "Until 21:37", the room and the progress bar during class, without "Ends in 9:39". The "Starts in"
   countdown before class stays; the compact island was already countdown-free (0.7.2). The app's Today card
   ("Now · 25 min left") wasn't part of the request and is unchanged.
2. **Final Exams in the timetable**, listed like courses but standing out more, with **no reminders**:
   - CourseKit `Exam` (`Exams.swift`, `ExamTests`): a dated sitting with its own start and end (not tied to the
     periods), room, seat, note, colour, and the course it was picked from. Ordering, upcoming / finished, the
     distance ("In 5 days", Tomorrow, Today, In progress, Done), the teaching week, and the **grid span**: where the
     times fall on the period rows (`PeriodSchedule.gridPosition`, clamped to the grid, at least one row tall).
   - Stored as `ExamRecord` in the timetable's store (never cleared by Storage). The store isn't versioned: only a
     new model and an attribute with a default were added, which SwiftData migrates by itself
     (`ExamStoreTests.timetableStoreFrom072Opens`).
   - Timetable: a glowing **Final Exams strip** above the days while exams lie ahead (the next one, how far off,
     +N), opening the **exam list** (Upcoming glowing, Finished dimmed; tap to edit, swipe or long-press to delete,
     long-press → Show in Timetable). In its week each exam is a **block on the grid** at its own times, over any
     class: the course colour plus the flowing "Exam" label, a thicker glowing rim and a wash of the colours (dimmed
     once over). The weekend columns appear for a weekend exam. + → New Exam / Final Exams.
   - Editor: pick a course (copies its name, colour and room) or type any name; date, start, end (the length is
     kept when the start moves), room, seat, note, colour.
   - Today: the day's exams in their own section above the schedule, glowing.
3. **Highlight** for courses and to-dos (a switch in their editors): the same flowing glow round the block on the
   grid and round the row on Today. Courses: `CourseRecord.isHighlighted` (not in CourseKit `Course`, whose JSON
   the widget and fixtures share; views read `\.highlightedCourses`). To-dos: `TodoRecord.isHighlighted` in
   **Planner schema V2** with a lightweight stage from V1 (`ExamStoreTests.plannerStoreFromV1Migrates`).
4. **The flowing glow** (`Views/FlowingGlow.swift`), after Siri's edge light and the Uiverse loader the owner sent
   (dexter-st, "wicked-elephant-4", MIT; only its idea of colours running through and a light that fades in and
   out is used, no code): Apple Intelligence's six colours as an angular gradient turning once every 4 s round
   the outline, a blurred halo breathing over 4 s, an optional faint wash inside; `FlowingTag` is a capsule label
   in the same colours with dark text. Reduce Motion stills it.

`ExamUITests` screenshots the strip, grid, list, editor and Today with an exam (English light and dark, Chinese
dark, classic light; `-examDemo` adds two exams ahead, one finished, a highlighted course and to-do) and adds an
exam by hand. Android isn't updated: the owner stopped StudyHour (2026-11-30); only the iOS app gets new versions.
