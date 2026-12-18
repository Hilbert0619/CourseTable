// POST /functions/v1/agent-todo — a to-do from the user's agent, for a token with "Can add to-dos"
// (scope todo:write). Body: {"title": "…", "due_date": "2026-12-18", "due_time": "15:00", "notes": "…"} or, instead
// of due_time, "after_course_id": "<course id>" (due when that class ends). due_date defaults to today in the user's
// time zone. The to-do is marked source = "muse"; the app shows it after its next sync. Nothing else can be changed
// or deleted (docs/agent-api.md).

import { localTime, type Snapshot, timeZoneOf } from "../_shared/agenda.ts";
import { AgentError, agentToken, errorResponse, json, rpc } from "../_shared/http.ts";

interface Body {
  title?: unknown;
  due_date?: unknown;
  due_time?: unknown;
  notes?: unknown;
  after_course_id?: unknown;
}

const date = /^\d{4}-\d{2}-\d{2}$/;
const time = /^([01]\d|2[0-3]):[0-5]\d$/;
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

Deno.serve(async (request) => {
  try {
    if (request.method !== "POST") throw new AgentError(405, "method_not_allowed", "Use POST");
    const token = agentToken(request);
    let body: Body;
    try {
      body = await request.json();
    } catch {
      throw new AgentError(400, "bad_request", "The body is JSON: {\"title\": …, \"due_date\": \"YYYY-MM-DD\"}");
    }
    const title = typeof body.title === "string" ? body.title.trim() : "";
    if (!title || title.length > 500) throw new AgentError(400, "bad_request", "title is 1–500 characters");
    const notes = body.notes === undefined || body.notes === null ? "" : body.notes;
    if (typeof notes !== "string" || notes.length > 2000) throw new AgentError(400, "bad_request", "notes is text, at most 2000 characters");
    const dueTime = body.due_time ?? null;
    if (dueTime !== null && (typeof dueTime !== "string" || !time.test(dueTime))) {
      throw new AgentError(400, "bad_request", "due_time is HH:MM (24-hour)");
    }
    const course = body.after_course_id ?? null;
    if (course !== null && (typeof course !== "string" || !uuid.test(course))) {
      throw new AgentError(400, "bad_request", "after_course_id is a course id from agent-read");
    }
    if (dueTime !== null && course !== null) throw new AgentError(400, "bad_request", "Give due_time or after_course_id, not both");

    let dueDate = body.due_date ?? null;
    if (dueDate === null) {
      // Today where the user is: the term's time zone.
      const snapshot = await rpc<Snapshot>("agent_snapshot", { agent_token: token, focus_days: 1 });
      dueDate = localTime(new Date(), timeZoneOf(snapshot)).date;
    }
    if (typeof dueDate !== "string" || !date.test(dueDate) || Number.isNaN(Date.parse(dueDate))) {
      throw new AgentError(400, "bad_request", "due_date is YYYY-MM-DD");
    }

    const todo = await rpc<Record<string, unknown>>("agent_add_todo", {
      agent_token: token, title, due_date: dueDate, due_time: dueTime, notes, after_course_id: course,
    });
    return json({ todo }, 201);
  } catch (error) {
    return errorResponse(error);
  }
});
