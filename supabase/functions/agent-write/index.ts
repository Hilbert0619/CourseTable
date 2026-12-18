// POST /functions/v1/agent-write — changes from the user's agent (docs/agent-api.md), for a token whose owner allowed
// them in CourseTable → Settings → Cloud Sync → AI Agent Access:
//   todo:write       add to-dos                         {"op": "create", "type": "todo", "fields": {…}}
//   todo:edit        edit, complete and reopen to-dos   "update" / "complete" / "reopen", with "id"
//   timetable:write  add and edit courses; set the term and the bell schedule
//   exam:write       add and edit exams
//   delete           delete to-dos, courses and exams   {"op": "delete", "type": …, "id": …}
// The body is one operation, a list of them, or {"operations": [...], "dry_run": true}. Up to 50 operations run
// together: all of them or none. Every change is listed in the app, where the owner can undo it. verify_jwt is off
// (config.toml): the database checks the token (public.agent_apply).

import { AgentError, agentToken, errorResponse, json, rpc } from "../_shared/http.ts";

type Operation = Record<string, unknown>;

/** The operations and dry_run from any of the three body shapes. */
function parse(body: unknown): { operations: Operation[]; dryRun: boolean } {
  if (Array.isArray(body)) return { operations: body as Operation[], dryRun: false };
  if (body && typeof body === "object") {
    const object = body as Record<string, unknown>;
    const dryRun = object.dry_run ?? false;
    if (typeof dryRun !== "boolean") throw new AgentError(400, "bad_request", "dry_run is true or false");
    if ("operations" in object) {
      if (!Array.isArray(object.operations)) throw new AgentError(400, "bad_request", "operations is a list");
      return { operations: object.operations as Operation[], dryRun };
    }
    if ("op" in object) {
      const { dry_run: _ignored, ...operation } = object;
      return { operations: [operation], dryRun };
    }
  }
  throw new AgentError(400, "bad_request",
    'The body is an operation {"op", "type", "id", "fields"}, a list of them, or {"operations": [...], "dry_run": false}');
}

Deno.serve(async (request) => {
  try {
    if (request.method !== "POST") throw new AgentError(405, "method_not_allowed", "Use POST");
    const token = agentToken(request);
    let body: unknown;
    try {
      body = await request.json();
    } catch {
      throw new AgentError(400, "bad_request", "The body is JSON");
    }
    const { operations, dryRun } = parse(body);
    if (operations.length === 0 || operations.length > 50) {
      throw new AgentError(400, "bad_request", "Send 1–50 operations");
    }
    const result = await rpc<{ dry_run: boolean; results: unknown[] }>("agent_apply", {
      agent_token: token, operations, dry_run: dryRun,
    });
    return json(result, 200);
  } catch (error) {
    return errorResponse(error);
  }
});
