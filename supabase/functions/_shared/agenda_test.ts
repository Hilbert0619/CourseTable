// deno test supabase/functions/_shared/agenda_test.ts (backend.yml). The cases mirror CourseKit's tests of weeks,
// odd/even weeks, sessions and to-do times, so the agent and the app agree.

import {
  addDays, busyRanges, classesOn, examsView, focusView, freeSlots, isoWeekday, localTime, nowView, openTodos, type Snapshot,
  startOfWeek, termStatus, timetableView, todayView, weekView,
} from "./agenda.ts";

function assertEquals(actual: unknown, expected: unknown, message = "") {
  const a = JSON.stringify(actual);
  const e = JSON.stringify(expected);
  if (a !== e) throw new Error(`${message}\n  expected ${e}\n  actual   ${a}`);
}

// Term from Monday 2026-09-07, 18 weeks, Shanghai. Week 15 is 2026-12-14 … 12-20 (odd), so Thursday 2026-12-17 is in an
// odd week.
const term = { id: "u", name: "Autumn", start_date: "2026-09-09", weeks: 18, time_zone: "Asia/Shanghai" };
const periods = [
  ["08:00", "08:45"], ["08:55", "09:40"], ["10:00", "10:45"], ["10:55", "11:40"],
  ["14:00", "14:45"], ["14:55", "15:40"], ["16:00", "16:45"], ["16:55", "17:40"],
].map(([start_time, end_time], i) => ({ period_index: i + 1, start_time, end_time }));

const course = (id: string, weekday: number, start: number, length: number, oddEven: "all" | "odd" | "even" = "all", first = 1, last = 18) =>
  ({ id, name: id, teacher: "", room: `R-${id}`, weekday, start_period: start, length, first_week: first, last_week: last, odd_even: oddEven });

const snapshot: Snapshot = {
  scopes: ["read"],
  term,
  periods,
  courses: [
    course("calculus", 4, 1, 2), // Thu 08:00–09:40, every week
    course("physics", 4, 3, 2, "even"), // Thu 10:00–11:40, even weeks only: not on 12-17
    course("english", 4, 5, 2, "odd"), // Thu 14:00–15:40, odd weeks: on 12-17
    course("history", 5, 1, 4), // Fri 08:00–11:40
    course("ghost", 4, 7, 4), // Thu periods 7–10: period 9 and 10 don't exist, so never shown
    course("early", 4, 7, 2, "all", 1, 10), // Thu 16:00–17:40 but only weeks 1–10
  ],
  exams: [{ id: "x", name: "Calculus final", course_id: "calculus", day: "2026-12-17", start_time: "16:00", end_time: "18:00", room: "Hall", seat: "12", note: "" }],
  todos: [
    { id: "t1", title: "Hand in homework", notes: "", due_date: "2026-12-17", due_time: null, after_course_id: "calculus", completed_at: null, is_highlighted: false, source: "app" },
    { id: "t2", title: "Buy milk", notes: "", due_date: "2026-12-17", due_time: "12:30", after_course_id: null, completed_at: null, is_highlighted: false, source: "muse" },
    { id: "t3", title: "Old task", notes: "", due_date: "2026-12-15", due_time: null, after_course_id: null, completed_at: null, is_highlighted: false, source: "app" },
    { id: "t4", title: "Done", notes: "", due_date: "2026-12-17", due_time: null, after_course_id: null, completed_at: "2026-12-17T01:00:00Z", is_highlighted: false, source: "app" },
    { id: "t5", title: "After physics", notes: "", due_date: "2026-12-17", due_time: null, after_course_id: "physics", completed_at: null, is_highlighted: false, source: "app" },
  ],
  focus_sessions: [
    { id: "f1", goal: "Words", started_at: "2026-12-16T23:30:00Z", ended_at: "2026-12-17T00:00:00Z", focus_seconds: 1500, planned_seconds: 1500, finished: true }, // 07:30 on 12-17 in Shanghai
    { id: "f2", goal: "Maths", started_at: "2026-12-16T12:00:00Z", ended_at: "2026-12-16T12:25:00Z", focus_seconds: 1200, planned_seconds: 1500, finished: false },
    { id: "f3", goal: "Maths", started_at: "2026-12-15T12:00:00Z", ended_at: "2026-12-15T12:25:00Z", focus_seconds: 600, planned_seconds: 1500, finished: false },
    { id: "f4", goal: "Old", started_at: "2026-12-13T12:00:00Z", ended_at: "2026-12-13T12:25:00Z", focus_seconds: 900, planned_seconds: 1500, finished: true },
  ],
};

// Shanghai is UTC+8.
const at = (local: string) => new Date(`${local}:00+08:00`);

Deno.test("dates: weekdays, Mondays, adding days across months", () => {
  assertEquals(isoWeekday("2026-12-17"), 4);
  assertEquals(isoWeekday("2026-12-20"), 7);
  assertEquals(startOfWeek("2026-12-20"), "2026-12-14");
  assertEquals(addDays("2026-12-30", 3), "2027-01-02");
  assertEquals(localTime(new Date("2026-12-16T16:30:00Z"), "Asia/Shanghai"), { date: "2026-12-17", minutes: 30, weekday: 4 });
});

Deno.test("term: week 1 is the week of the start day; before and after term", () => {
  assertEquals(termStatus(term, "2026-09-07"), { status: "in_progress", week: 1 });
  assertEquals(termStatus(term, "2026-09-13"), { status: "in_progress", week: 1 });
  assertEquals(termStatus(term, "2026-12-17"), { status: "in_progress", week: 15 });
  assertEquals(termStatus(term, "2026-09-01"), { status: "not_started", days_until_start: 6 });
  assertEquals(termStatus(term, "2027-01-11"), { status: "finished" });
  assertEquals(termStatus(null, "2026-12-17"), { status: "no_term" });
});

Deno.test("classes: odd/even weeks, week ranges, periods the schedule lacks", () => {
  const thursday = classesOn(snapshot, "2026-12-17").map((s) => `${s.course_id} ${s.start}-${s.end}`);
  assertEquals(thursday, ["calculus 08:00-09:40", "english 14:00-15:40"]);
  const evenThursday = classesOn(snapshot, "2026-12-10").map((s) => s.course_id);
  assertEquals(evenThursday, ["calculus", "physics"]);
  const week3 = classesOn(snapshot, "2026-09-24").map((s) => s.course_id);
  assertEquals(week3, ["calculus", "english", "early"]);
  assertEquals(classesOn(snapshot, "2027-01-14"), [], "no classes after term");
});

Deno.test("to-dos: after-class due at the class end, missing class, overdue, done left out", () => {
  const { due, overdue } = openTodos(snapshot, "2026-12-17");
  assertEquals(due.map((t) => `${t.id} ${t.due} ${t.missing_class}`), ["t5 null true", "t1 09:40 false", "t2 12:30 false"]);
  assertEquals(overdue.map((t) => t.id), ["t3"]);
});

Deno.test("free time: gaps between classes and exams, from now, at least 15 minutes", () => {
  assertEquals(busyRanges(snapshot, "2026-12-17"), [[480, 580], [840, 940], [960, 1080]]);
  const slots = freeSlots(snapshot, "2026-12-17", { minMinutes: 15, dayStart: "07:00", dayEnd: "23:00" });
  assertEquals(slots.map((s) => `${s.start}-${s.end}`), ["07:00-08:00", "09:40-14:00", "15:40-16:00", "18:00-23:00"]);
  const later = freeSlots(snapshot, "2026-12-17", { minMinutes: 30, dayStart: "07:00", dayEnd: "23:00" }, 9 * 60);
  assertEquals(later.map((s) => `${s.start}-${s.end}`), ["09:40-14:00", "18:00-23:00"]);
});

Deno.test("now: in class, with minutes left and the next free time after it", () => {
  const view = nowView(snapshot, at("2026-12-17T09:00"));
  assertEquals(view.in_class, true);
  assertEquals(view.current_class?.course_id, "calculus");
  assertEquals(view.current_class?.minutes_left, 40);
  assertEquals(view.next_class?.course_id, "english");
  assertEquals(view.next_class?.starts_in_minutes, 300);
  assertEquals(view.next_free_slot, { date: "2026-12-17", start: "09:40", end: "14:00", minutes: 260 });
  assertEquals(view.free_now, false);
});

Deno.test("now: a class ends at its end time; free between classes; exam counts as busy", () => {
  const atEnd = nowView(snapshot, at("2026-12-17T09:40"));
  assertEquals(atEnd.in_class, false);
  assertEquals(atEnd.free_now, true);
  const exam = nowView(snapshot, at("2026-12-17T17:00"));
  assertEquals(exam.in_exam, true);
  assertEquals(exam.current_exam?.minutes_left, 60);
  assertEquals(exam.next_free_slot?.start, "18:00");
  const night = nowView(snapshot, at("2026-12-17T23:30"));
  assertEquals(night.next_class?.course_id, "history");
  assertEquals(night.next_class?.date, "2026-12-18");
  assertEquals(night.next_free_slot?.date, "2026-12-18");
  assertEquals(night.next_free_slot?.start, "07:00");
});

Deno.test("today and week views", () => {
  const today = todayView(snapshot, at("2026-12-17T07:10"));
  assertEquals(today.date, "2026-12-17");
  assertEquals(today.term.week, 15);
  assertEquals(today.classes.length, 2);
  assertEquals(today.exams.length, 1);
  assertEquals(today.todos.length, 3);
  assertEquals(today.overdue_todos.length, 1);
  const week = weekView(snapshot, at("2026-12-17T07:10"), 1);
  assertEquals([week.start_date, week.end_date, week.term.week], ["2026-12-21", "2026-12-27", 16]);
  assertEquals(week.days[3].classes.map((s) => s.course_id), ["calculus", "physics"]);
});

Deno.test("focus: totals by local day, streak up to today", () => {
  const view = focusView(snapshot, at("2026-12-17T20:00"), 7);
  assertEquals([view.from, view.to], ["2026-12-11", "2026-12-17"]);
  assertEquals(view.by_day.slice(-4).map((d) => d.focus_seconds), [0, 600, 1200, 1500]);
  assertEquals(view.total_seconds, 1500 + 1200 + 600 + 900);
  assertEquals(view.streak_days, 3);
  assertEquals(view.focused_today, true);
  const morning = focusView(snapshot, at("2026-12-18T06:00"), 7);
  assertEquals(morning.streak_days, 3, "no focus yet today keeps yesterday's streak");
  assertEquals(morning.focused_today, false);
});

Deno.test("exams (0.8.1): upcoming with days until and week of term, in progress, past", () => {
  const withMore: Snapshot = {
    ...snapshot,
    exams: [
      ...snapshot.exams,
      { id: "y", name: "Physics final", course_id: null, day: "2026-12-24", start_time: "09:00", end_time: "11:00", room: "B", seat: "", note: "" },
      { id: "z", name: "Old quiz", course_id: null, day: "2026-12-10", start_time: "09:00", end_time: "10:00", room: "", seat: "", note: "" },
    ],
  };
  const before = examsView(withMore, at("2026-12-17T07:00"));
  assertEquals(before.upcoming.map((e) => `${e.id} ${e.days_until} ${e.week} ${e.weekday} ${e.status}`),
    ["x 0 15 4 upcoming", "y 7 16 4 upcoming"]);
  assertEquals(before.next?.id, "x");
  assertEquals(before.past.map((e) => e.id), ["z"]);
  const during = examsView(withMore, at("2026-12-17T17:00"));
  assertEquals(during.next?.status, "in_progress");
  const after = examsView(withMore, at("2026-12-17T18:00"));
  assertEquals([after.next?.id, after.past.map((e) => e.id).join(",")], ["y", "z,x"]);
});

Deno.test("timetable (0.8.1): term, periods, courses by day and period, permissions", () => {
  const view = timetableView({ ...snapshot, scopes: ["read", "timetable:write"] }, at("2026-12-17T07:00"));
  assertEquals([view.term.week, view.periods.length, view.courses.length], [15, 8, 6]);
  assertEquals(view.courses.slice(0, 3).map((c) => c.id), ["calculus", "physics", "english"]);
  assertEquals(view.permissions, ["read", "timetable:write"]);
  assertEquals(view.token_expires_at, null);
});
