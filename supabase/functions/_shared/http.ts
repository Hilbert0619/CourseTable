// What the agent functions share: reading the token, calling the database functions with the publishable key
// (the token is checked there, public.agent_token_owner), and JSON answers. No service-role key is used.

export class AgentError extends Error {
  constructor(readonly status: number, readonly code: string, message: string) {
    super(message);
  }
}

/** The token from `Authorization: Bearer ctk_…` or `X-Agent-Token: ctk_…`. */
export function agentToken(request: Request): string {
  const header = request.headers.get("x-agent-token") ?? request.headers.get("authorization") ?? "";
  const token = header.replace(/^Bearer\s+/i, "").trim();
  if (!token.startsWith("ctk_")) {
    throw new AgentError(401, "missing_token", "Send the agent token from CourseTable: Authorization: Bearer ctk_…");
  }
  return token;
}

function apiKey(): string {
  const keys = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  if (keys) {
    try {
      const parsed = JSON.parse(keys) as Record<string, string>;
      const key = parsed["default"] ?? Object.values(parsed)[0];
      if (key) return key;
    } catch {
      // fall through to the legacy key
    }
  }
  const legacy = Deno.env.get("SUPABASE_ANON_KEY");
  if (!legacy) throw new AgentError(500, "server_misconfigured", "The function has no API key");
  return legacy;
}

/** Calls a database function as an anonymous client; maps database errors to HTTP statuses. */
export async function rpc<T>(name: string, params: Record<string, unknown>): Promise<T> {
  const key = apiKey();
  const headers: Record<string, string> = { "Content-Type": "application/json", apikey: key };
  if (key.startsWith("eyJ")) headers["Authorization"] = `Bearer ${key}`; // legacy anon JWT
  const response = await fetch(`${Deno.env.get("SUPABASE_URL")}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers,
    body: JSON.stringify(params),
  });
  const text = await response.text();
  if (response.ok) return JSON.parse(text) as T;
  let error: { code?: string; message?: string } = {};
  try {
    error = JSON.parse(text);
  } catch {
    // not JSON
  }
  switch (error.code) {
    case "28000":
      throw new AgentError(401, "invalid_token", "The token is wrong or was revoked");
    case "42501":
      throw new AgentError(403, "forbidden", error.message ?? "Not allowed");
    case "54000":
      throw new AgentError(429, "limit_reached", error.message ?? "Too many requests");
    case "P0002":
      throw new AgentError(404, "not_found", error.message ?? "Not found");
    case "40001":
      throw new AgentError(409, "conflict", error.message ?? "Changed at the same time: read it again and retry");
    case "22023":
    case "22P02":
    case "22007":
    case "22008":
    case "23514":
    case "PGRST202":
      throw new AgentError(400, "bad_request", error.message ?? "Bad request");
    default:
      console.error(`rpc ${name} failed: ${response.status} ${text}`);
      throw new AgentError(502, "database_error", "The database didn't answer as expected");
  }
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body, null, 2), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" },
  });
}

export function errorResponse(error: unknown): Response {
  if (error instanceof AgentError) return json({ error: error.code, message: error.message }, error.status);
  console.error(error);
  return json({ error: "internal_error", message: "Something went wrong" }, 500);
}

/** `?at=2026-12-17T09:30:00+08:00` (for checking a view at another moment), else the current time. */
export function moment(url: URL): Date {
  const at = url.searchParams.get("at");
  if (!at) return new Date();
  const date = new Date(at);
  if (Number.isNaN(date.getTime())) throw new AgentError(400, "bad_request", "at must be an ISO 8601 date-time");
  return date;
}
