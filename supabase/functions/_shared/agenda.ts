// The agent views (docs/agent-api.md), worked out from public.agent_snapshot's JSON. The rules mirror CourseKit
// (Semester, CourseWeeks, Timetable.sessions, Timetable.resolve), so the agent sees what the app shows: weeks run
// Monday–Sunday from the Monday of the term's start week, odd/even weeks count from week 1, a class lasts from the
// start of its first period to the end of its last, and a class is in progress from its start until (not at) its end.
// No dependencies: unit-tested with `deno test` (agenda_test.ts).

export interface Term {
  id: string;
  name: string;
  start_date: string; // Monday of week 1 (any day of that week works)
  weeks: number;
  time_zone: string;
}

export interface Period {
  period_index: number;
  start_time: string; // "HH:MM"
  end_time: string;
}

export interface Course {
  id: string;
  name: string;
  teacher: string;
  room: string;
  weekday: number; // Monday = 1 … Sunday = 7
  start_period: number;
  length: number;
  first_week: number;
  last_week: number;
  odd_even: "all" | "odd" | "even";
  color?: number;
  is_highlighted?: boolean;
}

export interface Exam {
  id: string;
  name: string;
  course_id: string | null;
  color?: number;
  day: string;
  start_time: string;
  end_time: string;
  room: string;
  seat: string;
  note: string;
}

export interface Todo {
  id: string;
  title: string;
  notes: string;
  due_date: string;
  due_time: string | null;
  after_course_id: string | null;
  completed_at: string | null;
  is_highlighted: boolean;
  source: string;
  created_at?: string;
}

export interface FocusSession {
  id: string;
  goal: string;
  started_at: string;
  ended_at: string;
  focus_seconds: number;
  planned_seconds: number;
  finished: boolean;
}

export interface Snapshot {
  scopes: string[];
  /** 0.8.1: the token's name and expiry. */
  token?: { name: string; expires_at: string | null };
  term: Term | null;
  periods: Period[];
  courses: Course[];
  exams: Exam[];
  todos: Todo[];
  focus_sessions: FocusSession[];
}

export interface Options {
  /** Shortest gap worth reporting as free time, in minutes. */
  minMinutes: number;
  /** The part of the day free time is looked for in ("HH:MM"). */
  dayStart: string;
  dayEnd: string;
}

export const defaultOptions: Options = { minMinutes: 15, dayStart: "07:00", dayEnd: "23:00" };
export const defaultTimeZone = "Asia/Shanghai";

// ---------------------------------------------------------------------------------------------
// Dates ("YYYY-MM-DD") and times ("HH:MM" ↔ minutes after midnight).

const dayMs = 86_400_000;

function utcDay(date: string): number {
  const [y, m, d] = date.split("-").map(Number);
  return Date.UTC(y, m - 1, d);
}

export function addDays(date: string, days: number): string {
  return new Date(utcDay(date) + days * dayMs).toISOString().slice(0, 10);
}

export function daysBetween(from: string, to: string): number {
  return Math.round((utcDay(to) - utcDay(from)) / dayMs);
}

/** Monday = 1 … Sunday = 7. */
export function isoWeekday(date: string): number {
  const day = new Date(utcDay(date)).getUTCDay();
  return day === 0 ? 7 : day;
}

export function startOfWeek(date: string): string {
  return addDays(date, 1 - isoWeekday(date));
}

export function minutes(time: string): number {
  const [h, m] = time.split(":").map(Number);
  return h * 60 + m;
}

export function clock(total: number): string {
  const h = Math.floor(total / 60);
  const m = total % 60;
  return `${String(h).padStart(2, "0")}:${String(m).padStart(2, "0")}`;
}

/** The date, the minutes after midnight and the weekday of `instant` in `timeZone`. */
export function localTime(instant: Date, timeZone: string): { date: string; minutes: number; weekday: number } {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hourCycle: "h23",
  }).formatToParts(instant);
  const get = (type: string) => parts.find((p) => p.type === type)!.value;
  const date = `${get("year")}-${get("month")}-${get("day")}`;
  return { date, minutes: Number(get("hour")) * 60 + Number(get("minute")), weekday: isoWeekday(date) };
}

export function validTimeZone(timeZone: string | undefined): string {
  if (!timeZone) return defaultTimeZone;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone });
    return timeZone;
  } catch {
    return defaultTimeZone;
  }
}

// ---------------------------------------------------------------------------------------------
// The term and classes.

export type TermStatus =
  | { status: "no_term" }
  | { status: "not_started"; days_until_start: number }
  | { status: "in_progress"; week: number }
  | { status: "finished" };

export function termWeek(term: Term, date: string): number {
  return Math.floor(daysBetween(startOfWeek(term.start_date), date) / 7) + 1;
}

export function termStatus(term: Term | null, date: string): TermStatus {
  if (!term) return { status: "no_term" };
  const week = termWeek(term, date);
  if (week < 1) return { status: "not_started", days_until_start: daysBetween(date, startOfWeek(term.start_date)) };
  if (week > term.weeks) return { status: "finished" };
  return { status: "in_progress", week };
}

export function meetsInWeek(course: Course, week: number): boolean {
  if (week < course.first_week || week > course.last_week) return false;
  if (course.odd_even === "odd") return week % 2 !== 0;
  if (course.odd_even === "even") return week % 2 === 0;
  return true;
}

export interface ClassSession {
  kind: "class";
  course_id: string;
  name: string;
  teacher: string;
  room: string;
  date: string;
  week: number;
  start: string;
  end: string;
  periods: [number, number];
  is_highlighted: boolean;
}

export function classesOn(snapshot: Snapshot, date: string): ClassSession[] {
  const status = termStatus(snapshot.term, date);
  if (status.status !== "in_progress") return [];
  const periods = new Map(snapshot.periods.map((p) => [p.period_index, p]));
  const weekday = isoWeekday(date);
  const sessions: ClassSession[] = [];
  for (const course of snapshot.courses) {
    if (course.weekday !== weekday || !meetsInWeek(course, status.week)) continue;
    const last = course.start_period + Math.max(course.length, 1) - 1;
    const first = periods.get(course.start_period);
    const end = periods.get(last);
    if (!first || !end) continue; // periods the bell schedule doesn't have (CourseKit's timeSpan is nil)
    sessions.push({
      kind: "class", course_id: course.id, name: course.name, teacher: course.teacher, room: course.room, date,
      week: status.week, start: first.start_time, end: end.end_time, periods: [course.start_period, last],
      is_highlighted: course.is_highlighted ?? false,
    });
  }
  return sessions.sort((a, b) => minutes(a.start) - minutes(b.start) || a.periods[0] - b.periods[0]);
}

export interface ExamSession extends Exam {
  kind: "exam";
}

export function examsOn(snapshot: Snapshot, date: string): ExamSession[] {
  return snapshot.exams
    .filter((e) => e.day === date)
    .map((e) => ({ ...e, kind: "exam" as const }))
    .sort((a, b) => minutes(a.start_time) - minutes(b.start_time));
}

// ---------------------------------------------------------------------------------------------
// To-dos.

export interface ResolvedTodo extends Todo {
  /** "HH:MM" when it's due: its time, or when its class ends that day; null for anytime. */
  due: string | null;
  /** An after-class to-do whose class doesn't meet on its day. */
  missing_class: boolean;
}

export function resolveTodo(snapshot: Snapshot, todo: Todo): ResolvedTodo {
  if (todo.due_time) return { ...todo, due: todo.due_time.slice(0, 5), missing_class: false };
  if (todo.after_course_id) {
    const session = classesOn(snapshot, todo.due_date).find((s) => s.course_id === todo.after_course_id);
    return { ...todo, due: session?.end ?? null, missing_class: !session };
  }
  return { ...todo, due: null, missing_class: false };
}

function byDue(a: ResolvedTodo, b: ResolvedTodo): number {
  return a.due_date.localeCompare(b.due_date) || (a.due ? minutes(a.due) : -1) - (b.due ? minutes(b.due) : -1);
}

/** Unfinished to-dos due on `date`, and unfinished ones from before it (overdue). */
export function openTodos(snapshot: Snapshot, date: string): { due: ResolvedTodo[]; overdue: ResolvedTodo[] } {
  const open = snapshot.todos.filter((t) => !t.completed_at).map((t) => resolveTodo(snapshot, t));
  return {
    due: open.filter((t) => t.due_date === date).sort(byDue),
    overdue: open.filter((t) => t.due_date < date).sort(byDue),
  };
}

// ---------------------------------------------------------------------------------------------
// Free time.

export interface Slot {
  date: string;
  start: string;
  end: string;
  minutes: number;
}

/** Classes and exams of `date` as [start, end) minute ranges, merged where they touch or overlap. */
export function busyRanges(snapshot: Snapshot, date: string): Array<[number, number]> {
  const ranges: Array<[number, number]> = [
    ...classesOn(snapshot, date).map((s) => [minutes(s.start), minutes(s.end)] as [number, number]),
    ...examsOn(snapshot, date).map((e) => [minutes(e.start_time), minutes(e.end_time)] as [number, number]),
  ].filter(([a, b]) => b > a).sort((a, b) => a[0] - b[0]);
  const merged: Array<[number, number]> = [];
  for (const range of ranges) {
    const last = merged[merged.length - 1];
    if (last && range[0] <= last[1]) last[1] = Math.max(last[1], range[1]);
    else merged.push([...range]);
  }
  return merged;
}

/** Gaps of at least `minMinutes` between classes and exams, from `fromMinutes` (or the day's start) to the day's end. */
export function freeSlots(snapshot: Snapshot, date: string, options: Options, fromMinutes?: number): Slot[] {
  const dayEnd = minutes(options.dayEnd);
  let cursor = Math.max(minutes(options.dayStart), fromMinutes ?? 0);
  const slots: Slot[] = [];
  const push = (start: number, end: number) => {
    if (end - start >= options.minMinutes) slots.push({ date, start: clock(start), end: clock(end), minutes: end - start });
  };
  for (const [start, end] of busyRanges(snapshot, date)) {
    if (end <= cursor) continue;
    if (start > cursor) push(cursor, Math.min(start, dayEnd));
    cursor = Math.max(cursor, end);
    if (cursor >= dayEnd) break;
  }
  if (cursor < dayEnd) push(cursor, dayEnd);
  return slots;
}

// ---------------------------------------------------------------------------------------------
// Views.

/** The term on `date`, always with the same fields (null where they don't apply), so agents can rely on its shape. */
function termInfo(snapshot: Snapshot, date: string) {
  const status = termStatus(snapshot.term, date);
  return {
    name: snapshot.term?.name ?? null,
    start_date: snapshot.term ? startOfWeek(snapshot.term.start_date) : null,
    total_weeks: snapshot.term?.weeks ?? null,
    status: status.status,
    week: status.status === "in_progress" ? status.week : null,
    days_until_start: status.status === "not_started" ? status.days_until_start : null,
  };
}

export function timeZoneOf(snapshot: Snapshot): string {
  return validTimeZone(snapshot.term?.time_zone);
}

/** Today's classes (with times and rooms), exams, unfinished to-dos and the week of term. */
export function todayView(snapshot: Snapshot, now: Date, options: Options = defaultOptions) {
  const timeZone = timeZoneOf(snapshot);
  const local = localTime(now, timeZone);
  const todos = openTodos(snapshot, local.date);
  return {
    view: "today",
    date: local.date,
    weekday: local.weekday,
    now: clock(local.minutes),
    time_zone: timeZone,
    term: termInfo(snapshot, local.date),
    classes: classesOn(snapshot, local.date),
    exams: examsOn(snapshot, local.date),
    todos: todos.due,
    overdue_todos: todos.overdue,
    free_slots: freeSlots(snapshot, local.date, options),
  };
}

/** The week `offset` weeks from this one: each day's classes, exams and to-dos. */
export function weekView(snapshot: Snapshot, now: Date, offset = 0) {
  const timeZone = timeZoneOf(snapshot);
  const local = localTime(now, timeZone);
  const monday = addDays(startOfWeek(local.date), offset * 7);
  const days = Array.from({ length: 7 }, (_, i) => addDays(monday, i)).map((date) => ({
    date,
    weekday: isoWeekday(date),
    classes: classesOn(snapshot, date),
    exams: examsOn(snapshot, date),
    todos: snapshot.todos.filter((t) => t.due_date === date).map((t) => resolveTodo(snapshot, t)).sort(byDue),
  }));
  return {
    view: "week",
    offset,
    time_zone: timeZone,
    start_date: monday,
    end_date: addDays(monday, 6),
    term: termInfo(snapshot, monday),
    days,
  };
}

/** Whether a class or exam is on now, the current and next class, and the next free time. */
export function nowView(snapshot: Snapshot, now: Date, options: Options = defaultOptions) {
  const timeZone = timeZoneOf(snapshot);
  const local = localTime(now, timeZone);
  const t = local.minutes;
  const today = classesOn(snapshot, local.date);
  const current = today.find((s) => minutes(s.start) <= t && t < minutes(s.end)) ?? null;
  const exam = examsOn(snapshot, local.date).find((e) => minutes(e.start_time) <= t && t < minutes(e.end_time)) ?? null;

  let next: (ClassSession & { starts_in_minutes: number }) | null = null;
  for (let day = 0; day <= 14 && !next; day++) {
    const date = addDays(local.date, day);
    const found = classesOn(snapshot, date).find((s) => day > 0 || minutes(s.start) > t);
    if (found) next = { ...found, starts_in_minutes: day * 1440 + minutes(found.start) - t };
  }

  let nextFree: Slot | null = null;
  for (let day = 0; day <= 7 && !nextFree; day++) {
    const date = addDays(local.date, day);
    nextFree = freeSlots(snapshot, date, options, day === 0 ? t : undefined)[0] ?? null;
  }

  return {
    view: "now",
    date: local.date,
    now: clock(t),
    weekday: local.weekday,
    time_zone: timeZone,
    term: termInfo(snapshot, local.date),
    in_class: current !== null,
    current_class: current ? { ...current, minutes_left: minutes(current.end) - t } : null,
    in_exam: exam !== null,
    current_exam: exam ? { ...exam, minutes_left: minutes(exam.end_time) - t } : null,
    next_class: next,
    free_now: !current && !exam && nextFree !== null && nextFree.date === local.date && minutes(nextFree.start) <= t,
    next_free_slot: nextFree,
    free_slots_today: freeSlots(snapshot, local.date, options, t),
  };
}

/** Focus time of the last `days` days (today included), by day, with the streak of days with focus up to today. */
export function focusView(snapshot: Snapshot, now: Date, days = 7) {
  const timeZone = timeZoneOf(snapshot);
  const local = localTime(now, timeZone);
  const count = Math.min(Math.max(Math.trunc(days) || 7, 1), 90);
  const first = addDays(local.date, 1 - count);
  const sessions = snapshot.focus_sessions
    .map((s) => ({ ...s, date: localTime(new Date(s.started_at), timeZone).date }))
    .filter((s) => s.date >= first && s.date <= local.date)
    .sort((a, b) => a.started_at.localeCompare(b.started_at));
  const byDay = Array.from({ length: count }, (_, i) => addDays(first, i)).map((date) => {
    const mine = sessions.filter((s) => s.date === date);
    return {
      date,
      focus_seconds: mine.reduce((sum, s) => sum + s.focus_seconds, 0),
      sessions: mine.length,
      finished: mine.filter((s) => s.finished).length,
    };
  });
  let streak = 0;
  for (let i = byDay.length - 1; i >= 0; i--) {
    if (byDay[i].focus_seconds > 0) streak++;
    // Today without focus yet doesn't break the streak that ended yesterday.
    else if (i === byDay.length - 1) continue;
    else break;
  }
  return {
    view: "focus",
    days: count,
    time_zone: timeZone,
    from: first,
    to: local.date,
    total_seconds: byDay.reduce((sum, d) => sum + d.focus_seconds, 0),
    sessions_count: sessions.length,
    finished_count: sessions.filter((s) => s.finished).length,
    streak_days: streak,
    focused_today: byDay[byDay.length - 1].focus_seconds > 0,
    by_day: byDay,
    sessions,
  };
}

/** Exams from today on (and those of the last 30 days, `past`), each with its weekday, the week of term and how many
 * days away it is; `next` is the first one not finished yet. */
export function examsView(snapshot: Snapshot, now: Date) {
  const timeZone = timeZoneOf(snapshot);
  const local = localTime(now, timeZone);
  const describe = (e: Exam) => {
    const status = termStatus(snapshot.term, e.day);
    const started = e.day < local.date || (e.day === local.date && minutes(e.start_time) <= local.minutes);
    const finished = e.day < local.date || (e.day === local.date && minutes(e.end_time) <= local.minutes);
    return {
      ...e,
      weekday: isoWeekday(e.day),
      week: status.status === "in_progress" ? status.week : null,
      days_until: daysBetween(local.date, e.day),
      status: finished ? "finished" : started ? "in_progress" : "upcoming",
    };
  };
  const all = [...snapshot.exams]
    .sort((a, b) => a.day.localeCompare(b.day) || minutes(a.start_time) - minutes(b.start_time))
    .map(describe);
  const upcoming = all.filter((e) => e.status !== "finished");
  return {
    view: "exams",
    date: local.date,
    now: clock(local.minutes),
    time_zone: timeZone,
    next: upcoming[0] ?? null,
    upcoming,
    past: all.filter((e) => e.status === "finished"),
  };
}

/** Everything the agent needs to edit the timetable: the term, the bell schedule, every course with its id, and what
 * this token may change. */
export function timetableView(snapshot: Snapshot, now: Date) {
  const timeZone = timeZoneOf(snapshot);
  const local = localTime(now, timeZone);
  return {
    view: "timetable",
    date: local.date,
    time_zone: timeZone,
    term: termInfo(snapshot, local.date),
    periods: snapshot.periods,
    courses: [...snapshot.courses].sort((a, b) => a.weekday - b.weekday || a.start_period - b.start_period),
    permissions: snapshot.scopes,
    token_expires_at: snapshot.token?.expires_at ?? null,
  };
}
