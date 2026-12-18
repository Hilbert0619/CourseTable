// GET /functions/v1/agent-read?view=today|week|now|focus|exams|timetable — the user's timetable, exams, to-dos and
// focus time for their agent (docs/agent-api.md). Read-only (changes go through agent-write).
// Authorization: Bearer ctk_… (a token made in CourseTable → Settings → Cloud Sync → AI Agent Access). verify_jwt is
// off (config.toml): the token is checked by the database.

import {
  defaultOptions, examsView, focusView, nowView, type Options, type Snapshot, timetableView, todayView, weekView,
} from "../_shared/agenda.ts";
import { AgentError, agentToken, errorResponse, json, moment, rpc } from "../_shared/http.ts";

const views = ["today", "week", "now", "focus", "exams", "timetable"];

function options(url: URL): Options {
  const time = /^([01]\d|2[0-3]):[0-5]\d$/;
  const start = url.searchParams.get("day_start") ?? defaultOptions.dayStart;
  const end = url.searchParams.get("day_end") ?? defaultOptions.dayEnd;
  const min = Number(url.searchParams.get("min_minutes") ?? defaultOptions.minMinutes);
  if (!time.test(start) || !time.test(end) || start >= end) {
    throw new AgentError(400, "bad_request", "day_start and day_end are HH:MM, start before end");
  }
  if (!Number.isFinite(min) || min < 1 || min > 600) throw new AgentError(400, "bad_request", "min_minutes is 1–600");
  return { dayStart: start, dayEnd: end, minMinutes: Math.trunc(min) };
}

function integer(url: URL, name: string, fallback: number, min: number, max: number): number {
  const raw = url.searchParams.get(name);
  if (raw === null) return fallback;
  const value = Number(raw);
  if (!Number.isInteger(value) || value < min || value > max) {
    throw new AgentError(400, "bad_request", `${name} is a whole number from ${min} to ${max}`);
  }
  return value;
}

Deno.serve(async (request) => {
  try {
    if (request.method !== "GET") throw new AgentError(405, "method_not_allowed", "Use GET");
    const url = new URL(request.url);
    const view = url.searchParams.get("view") ?? "today";
    if (!views.includes(view)) throw new AgentError(400, "bad_request", `view is one of ${views.join(", ")}`);
    const token = agentToken(request);
    const at = moment(url);
    const days = integer(url, "days", 7, 1, 90);
    const snapshot = await rpc<Snapshot>("agent_snapshot", { agent_token: token, focus_days: view === "focus" ? days + 1 : 7 });
    switch (view) {
      case "week":
        return json(weekView(snapshot, at, integer(url, "offset", 0, -30, 30)));
      case "now":
        return json(nowView(snapshot, at, options(url)));
      case "focus":
        return json(focusView(snapshot, at, days));
      case "exams":
        return json(examsView(snapshot, at));
      case "timetable":
        return json(timetableView(snapshot, at));
      default:
        return json(todayView(snapshot, at, options(url)));
    }
  } catch (error) {
    return errorResponse(error);
  }
});
