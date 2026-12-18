#!/usr/bin/env bash
# End-to-end check of the API the app uses, against the local Supabase stack (run by backend.yml).
# Signs up two learners and goes through auth, the REST API and row-level security over HTTP.
set -euo pipefail

status=$(supabase status -o json)
API=$(jq -r '.API_URL' <<<"$status")
KEY=$(jq -r '.PUBLISHABLE_KEY // .ANON_KEY' <<<"$status")
BOOK=00000000-0000-4000-8000-000000000001
PASSWORD='correct-horse-7'
failures=0
tmp=$(mktemp -d)

check() { # description expected actual
  if [[ "$2" == "$3" ]]; then
    echo "ok - $1"
  else
    echo "not ok - $1 (expected '$2', got '$3')"
    failures=$((failures + 1))
  fi
}

# request METHOD PATH TOKEN [BODY] [HEADER]... → sets CODE, BODY and HEADERS.
request() {
  local method=$1 path=$2 token=$3 body=${4:-}
  shift 4 2>/dev/null || shift $#
  local args=(-s -o "$tmp/body" -D "$tmp/headers" -w '%{http_code}' -X "$method" "$API$path"
              -H "apikey: $KEY" -H 'Content-Type: application/json')
  if [[ -n "$token" ]]; then
    args+=(-H "Authorization: Bearer $token")
  elif [[ "$KEY" == eyJ* ]]; then
    args+=(-H "Authorization: Bearer $KEY")  # legacy anon key
  fi
  for header in "$@"; do args+=(-H "$header"); done
  [[ -n "$body" ]] && args+=(-d "$body")
  CODE=$(curl "${args[@]}")
  BODY=$(cat "$tmp/body")
  HEADERS=$(tr -d '\r' < "$tmp/headers")
}

sign_up() { # email → prints access token
  request POST /auth/v1/signup "" "{\"email\": \"$1\", \"password\": \"$PASSWORD\"}"
  [[ "$CODE" == 200 ]] || { echo "sign-up of $1 failed: $CODE $BODY" >&2; exit 1; }
  jq -r '.access_token' <<<"$BODY"
}

A=$(sign_up learner-a@example.com)
B=$(sign_up learner-b@example.com)
check "sign-up returns a session" "true" "$([[ ${#A} -gt 100 ]] && echo true || echo false)"

# Anonymous clients get nothing.
request GET '/rest/v1/words?select=headword&limit=1' ""
check "anonymous clients cannot read words" "denied" "$([[ $CODE == 401 || $CODE == 403 ]] && echo denied || echo "$CODE")"

# Focus wallpapers: readable without an account, the pictures in the public bucket (seeded from supabase/wallpapers).
request GET '/rest/v1/focus_wallpapers?select=id,url,width,height,color,focus_y,author&order=id' ""
check "anonymous clients read the wallpapers" "30" "$(jq length <<<"$BODY")"
check "the rows name the files in supabase/wallpapers" "$(ls supabase/wallpapers | wc -l)" \
  "$(jq -r '.[].url | split("/") | last' <<<"$BODY" | while read -r name; do [[ -f "supabase/wallpapers/$name" ]] && echo "$name"; done | wc -l)"
file=$(jq -r '.[0].url | split("/") | last' <<<"$BODY")
picture=$(curl -s -o "$tmp/wallpaper.jpg" -w '%{http_code} %{content_type}' "$API/storage/v1/object/public/wallpapers/$file")
check "a picture downloads from the public bucket without a key" "200 image/jpeg" "$picture"
check "it is the file from supabase/wallpapers" "$(sha256sum < "supabase/wallpapers/$file")" "$(sha256sum < "$tmp/wallpaper.jpg")"

# Words and the system book.
request GET '/rest/v1/words?select=headword&limit=1' "$A" "" 'Prefer: count=exact'
check "a learner reads words" "4801" "$(grep -i '^content-range:' <<<"$HEADERS" | sed 's/.*\///')"
request GET '/rest/v1/words?select=id&limit=5000' "$A" ""
check "one request returns at most 1000 rows (the app pages)" "1000" "$(jq length <<<"$BODY")"
request GET "/rest/v1/book_entries?select=position,headword,words(display,translation_zh)&book_id=eq.$BOOK&order=position&limit=2" "$A" ""
check "the book downloads in study order with its words" "government government" \
  "$(jq -r '.[0] | "\(.headword) \(.words.display)"' <<<"$BODY")"

# Answers: append-only, safe to upload twice.
logs='[{"id": "10000000-0000-4000-8000-000000000001", "headword": "abandon", "rating": 3, "mode": "choice",
        "reviewed_at": "2026-09-30T10:00:00Z", "study_day": 20361, "duration_ms": 4000},
       {"id": "10000000-0000-4000-8000-000000000002", "headword": "abandon", "rating": 3, "mode": "recognition",
        "reviewed_at": "2026-09-30T10:10:00Z", "study_day": 20361, "duration_ms": 2500}]'
request POST /rest/v1/review_logs "$A" "$logs" 'Prefer: resolution=ignore-duplicates,return=minimal'
check "a learner uploads answers" "201" "$CODE"
request POST /rest/v1/review_logs "$A" "$logs" 'Prefer: resolution=ignore-duplicates,return=minimal'
check "uploading the same answers again is harmless" "201" "$CODE"
request GET '/rest/v1/review_logs?select=id,received_at&received_at=gt.2026-01-01T00:00:00Z&order=received_at' "$A" ""
check "pulling answers since a cursor returns each once" "2" "$(jq length <<<"$BODY")"
request PATCH '/rest/v1/review_logs?id=eq.10000000-0000-4000-8000-000000000001' "$A" '{"rating": 1}'
check "answers cannot be changed" "denied" "$([[ $CODE == 401 || $CODE == 403 ]] && echo denied || echo "$CODE")"
request GET '/rest/v1/review_logs?select=id' "$B" ""
check "another learner sees none of them" "0" "$(jq length <<<"$BODY")"

# Favourites and settings: newest edit wins.
request POST /rest/v1/favorites "$A" '{"headword": "abandon", "is_favorite": true, "updated_at": "2026-09-30T12:00:00Z"}' \
  'Prefer: resolution=merge-duplicates,return=minimal'
check "a learner marks a favourite" "201" "$CODE"
request POST /rest/v1/favorites "$A" '{"headword": "abandon", "is_favorite": false, "updated_at": "2026-09-30T11:00:00Z"}' \
  'Prefer: resolution=merge-duplicates,return=minimal'
request GET '/rest/v1/favorites?select=is_favorite&headword=eq.abandon' "$A" ""
check "an older edit from another device is ignored" "true" "$(jq -r '.[0].is_favorite' <<<"$BODY")"
request POST /rest/v1/user_settings "$A" "{\"book_id\": \"$BOOK\", \"daily_new_words\": 30, \"updated_at\": \"2026-09-30T12:00:00Z\"}" \
  'Prefer: resolution=merge-duplicates,return=representation'
check "a learner saves settings" "30" "$(jq -r '.[0].daily_new_words' <<<"$BODY")"

# Timetable sync (0.8.0): upserts by id, newest edit wins, the pull cursor.
TERM=30000000-0000-4000-8000-000000000001
CALC=30000000-0000-4000-8000-000000000002
ENGL=30000000-0000-4000-8000-000000000003
request POST /rest/v1/terms "$A" "{\"id\": \"$TERM\", \"name\": \"Autumn\", \"start_date\": \"2026-09-07\", \"weeks\": 18,
  \"time_zone\": \"Asia/Shanghai\", \"edited_at\": \"2026-12-17T00:00:00Z\", \"deleted_at\": null}" 'Prefer: resolution=merge-duplicates,return=minimal'
check "a device uploads the term" "201" "$CODE"
periods='[{"period_index": 1, "start_time": "08:00", "end_time": "08:45", "edited_at": "2026-12-17T00:00:00Z", "deleted_at": null},
          {"period_index": 2, "start_time": "08:55", "end_time": "09:40", "edited_at": "2026-12-17T00:00:00Z", "deleted_at": null},
          {"period_index": 3, "start_time": "10:00", "end_time": "10:45", "edited_at": "2026-12-17T00:00:00Z", "deleted_at": null},
          {"period_index": 4, "start_time": "10:55", "end_time": "11:40", "edited_at": "2026-12-17T00:00:00Z", "deleted_at": null}]'
request POST '/rest/v1/period_times?on_conflict=user_id,period_index' "$A" "$periods" 'Prefer: resolution=merge-duplicates,return=minimal'
check "and the bell schedule" "201" "$CODE"
courses="[{\"id\": \"$CALC\", \"name\": \"Calculus\", \"teacher\": \"Li\", \"room\": \"A101\", \"weekday\": 4, \"start_period\": 1, \"length\": 2,
           \"first_week\": 1, \"last_week\": 16, \"odd_even\": \"all\", \"color\": 2, \"is_highlighted\": false,
           \"edited_at\": \"2026-12-17T00:00:00Z\", \"deleted_at\": null},
          {\"id\": \"$ENGL\", \"name\": \"English\", \"teacher\": \"\", \"room\": \"B2\", \"weekday\": 4, \"start_period\": 3, \"length\": 2,
           \"first_week\": 1, \"last_week\": 16, \"odd_even\": \"even\", \"color\": 3, \"is_highlighted\": false,
           \"edited_at\": \"2026-12-17T00:00:00Z\", \"deleted_at\": null}]"
before=$(date -u +%Y-%m-%dT%H:%M:%S.000Z)
sleep 1
request POST /rest/v1/courses "$A" "$courses" 'Prefer: resolution=merge-duplicates,return=minimal'
check "and courses" "201" "$CODE"
request POST /rest/v1/courses "$A" "$courses" 'Prefer: resolution=merge-duplicates,return=minimal'
request GET "/rest/v1/courses?select=id,week_range&updated_at=gt.$before&order=updated_at" "$A" ""
check "uploading twice leaves one row each; the pull cursor finds them" "2 1-16" "$(jq -r '"\(length) \(.[0].week_range)"' <<<"$BODY")"
request GET '/rest/v1/courses?select=id' "$B" ""
check "another account sees none of them" "0" "$(jq length <<<"$BODY")"

# The agent API: Edge Functions agent-read and agent-todo with tokens made in the app.
agent() { # METHOD PATH TOKEN [BODY] → sets CODE and BODY (only the agent token: no apikey, like Muse)
  local args=(-s -o "$tmp/agent" -w '%{http_code}' -X "$1" "$API/functions/v1/$2" -H 'Content-Type: application/json')
  [[ -n "$3" ]] && args+=(-H "Authorization: Bearer $3")
  [[ -n "${4:-}" ]] && args+=(-d "$4")
  CODE=$(curl "${args[@]}")
  BODY=$(cat "$tmp/agent")
}
for _ in $(seq 1 30); do  # the edge runtime may still be starting
  agent GET 'agent-read?view=now' ""
  [[ "$CODE" == 401 ]] && break
  sleep 2
done
check "agent-read without a token is refused" "401" "$CODE"
request POST /rest/v1/rpc/create_agent_token "$A" '{"token_name": "Muse"}'
READ=$(jq -r '.[0].token' <<<"$BODY")
check "the app makes a read-only token" "ctk_" "${READ:0:4}"
request POST /rest/v1/rpc/create_agent_token "$A" '{"token_name": "Muse (to-dos)", "token_scopes": ["todo:write"]}'
WRITE=$(jq -r '.[0].token' <<<"$BODY")
request POST /rest/v1/rpc/create_agent_token "$B" '{"token_name": "B"}'
OTHER=$(jq -r '.[0].token' <<<"$BODY")

# Thursday 2026-12-17 is in week 15 (odd): Calculus 08:00–09:40 meets, English (even weeks) doesn't.
agent GET 'agent-read?view=now&at=2026-12-17T09:00:00%2B08:00' "$READ"
check "view=now: in class, which, minutes left" "200 true Calculus 40" \
  "$CODE $(jq -r '"\(.in_class) \(.current_class.name) \(.current_class.minutes_left)"' <<<"$BODY")"
check "view=now: the next free time after the class" "09:40 23:00" "$(jq -r '"\(.next_free_slot.start) \(.next_free_slot.end)"' <<<"$BODY")"
agent GET 'agent-read?view=today&at=2026-12-17T07:00:00%2B08:00' "$READ"
check "view=today: the week of term and the classes that meet (odd/even weeks)" "15 Calculus" \
  "$(jq -r '"\(.term.week) \([.classes[].name] | join(","))"' <<<"$BODY")"
agent GET 'agent-read?view=week&offset=-1&at=2026-12-17T07:00:00%2B08:00' "$READ"
check "view=week: last week's Thursday has both (week 14, even)" "14 Calculus,English" \
  "$(jq -r '"\(.term.week) \([.days[3].classes[].name] | join(","))"' <<<"$BODY")"
agent GET 'agent-read?view=focus&days=7' "$READ"
check "view=focus answers" "200 7" "$CODE $(jq -r '.days' <<<"$BODY")"
agent GET 'agent-read?view=today' "ctk_wrong"
check "a wrong token is refused" "401" "$CODE"
agent GET 'agent-read?view=today&at=2026-12-17T07:00:00%2B08:00' "$OTHER"
check "another account's token sees none of it" "200 0" "$CODE $(jq -r '.classes | length' <<<"$BODY")"
agent GET 'agent-read?view=soon' "$READ"
check "an unknown view is a bad request" "400" "$CODE"

agent POST agent-todo "$READ" '{"title": "Hand in essay", "due_date": "2026-12-18", "due_time": "15:00"}'
check "a read-only token cannot add to-dos" "403" "$CODE"
agent POST agent-todo "$WRITE" '{"title": "Hand in essay", "due_date": "2026-12-18", "due_time": "15:00", "notes": "Room 204"}'
check "a token with to-dos allowed adds one" "201 muse" "$CODE $(jq -r '.todo.source' <<<"$BODY")"
agent POST agent-todo "$WRITE" '{"title": "After class", "after_course_id": "'"$CALC"'"}'
check "due when a class ends, today by default" "201" "$CODE"
agent POST agent-todo "$WRITE" '{"title": ""}'
check "a to-do needs a title" "400" "$CODE"
request GET '/rest/v1/todos?select=title,due_time,notes,source&source=eq.muse&order=created_at' "$A" ""
check "the app pulls the agent's to-dos" "Hand in essay 15:00:00 Room 204" "$(jq -r '.[0] | "\(.title) \(.due_time) \(.notes)"' <<<"$BODY")"

# 0.8.1: agent-write, the exams and timetable views, the activity log and undo.
request POST /rest/v1/rpc/create_agent_token "$A" '{"token_name": "Muse (all)", "token_scopes": ["todo:write", "todo:edit", "timetable:write", "exam:write", "delete"], "expires_in_days": 30}'
ALL=$(jq -r '.[0].token' <<<"$BODY")
check "a token with every permission, expiring" "true" "$(jq -r '.[0].expires_at != null and (.[0].scopes | length) == 6' <<<"$BODY")"
agent GET 'agent-read?view=timetable' "$ALL"
check "view=timetable: the courses with their ids, and what the token may do" "200 2 6" \
  "$CODE $(jq -r '"\([.courses[] | select(.id != null)] | length) \(.permissions | length)"' <<<"$BODY")"
agent POST agent-write "$ALL" '{"op": "create", "type": "exam", "fields": {"course_id": "'"$CALC"'", "day": "2026-12-24", "start_time": "09:00", "end_time": "11:00", "seat": "12"}}'
check "agent-write: one operation adds an exam (named after its course)" "200 Calculus A101" \
  "$CODE $(jq -r '.results[0].item | "\(.name) \(.room)"' <<<"$BODY")"
agent GET 'agent-read?view=exams&at=2026-12-17T07:00:00%2B08:00' "$ALL"
check "view=exams: the next exam, days away" "Calculus 7" "$(jq -r '"\(.next.name) \(.next.days_until)"' <<<"$BODY")"
agent POST agent-write "$ALL" '[{"op": "update", "type": "course", "id": "'"$CALC"'", "fields": {"room": "C303"}},
  {"op": "create", "type": "course", "fields": {"name": "Seminar", "weekday": 2, "start_period": 3}}]'
check "a list of operations runs together" "200 C303 Seminar" "$CODE $(jq -r '"\(.results[0].item.room) \(.results[1].item.name)"' <<<"$BODY")"
agent POST agent-write "$ALL" '{"operations": [{"op": "create", "type": "course", "fields": {"name": "Dry", "weekday": 1, "start_period": 1}}], "dry_run": true}'
check "a dry run answers" "200 true Dry" "$CODE $(jq -r '"\(.dry_run) \(.results[0].item.name)"' <<<"$BODY")"
request GET '/rest/v1/courses?select=name&name=eq.Dry' "$A" ""
check "but keeps nothing" "0" "$(jq length <<<"$BODY")"
agent POST agent-write "$ALL" '[{"op": "create", "type": "course", "fields": {"name": "A", "weekday": 1, "start_period": 1}},
  {"op": "create", "type": "course", "fields": {"name": "B", "weekday": 8, "start_period": 1}}]'
check "a bad operation fails the whole list, named" "400 operations[1]" "$CODE $(jq -r '.message | split(":")[0]' <<<"$BODY")"
agent POST agent-write "$READ" '{"op": "create", "type": "todo", "fields": {"title": "x"}}'
check "a read-only token writes nothing" "403" "$CODE"
agent POST agent-write "$ALL" '{"op": "update", "type": "exam", "id": "00000000-0000-4000-8000-00000000dead", "fields": {"room": "x"}}'
check "an unknown id is not found" "404" "$CODE"
agent GET agent-write "$ALL"
check "agent-write takes POST" "405" "$CODE"
request GET '/rest/v1/todos?select=id&title=eq.Hand%20in%20essay' "$A" ""
ESSAY=$(jq -r '.[0].id' <<<"$BODY")
agent POST agent-write "$ALL" '{"op": "complete", "type": "todo", "id": "'"$ESSAY"'"}'
check "the agent ticks off a to-do" "200 true" "$CODE $(jq -r '.results[0].item.completed_at != null' <<<"$BODY")"
request GET '/rest/v1/agent_activity?select=id,op,item_type,summary,token_name&order=created_at' "$A" ""
check "the app lists what the agent changed, with the token's name" "true Muse (all)" \
  "$(jq -r '"\(length >= 5) \(.[] | select(.op == "update") | .token_name)"' <<<"$BODY")"
request POST /rest/v1/rpc/undo_agent_activity "$A" "{\"activity_id\": \"$(jq -r '.[] | select(.op == "update" and .item_type == "course") | .id' <<<"$BODY")\"}"
check "the owner undoes the room change" "200" "$CODE"
request GET "/rest/v1/courses?select=room&id=eq.$CALC" "$A" ""
check "the course has its old room again" "A101" "$(jq -r '.[0].room' <<<"$BODY")"
request GET '/rest/v1/agent_activity?select=id' "$B" ""
check "another account sees none of it" "0" "$(jq length <<<"$BODY")"

request GET '/rest/v1/agent_tokens?select=id,name&name=eq.Muse' "$A" ""
request POST /rest/v1/rpc/revoke_agent_token "$A" "{\"token_id\": \"$(jq -r '.[0].id' <<<"$BODY")\"}"
agent GET 'agent-read?view=today' "$READ"
check "a revoked token is refused" "401" "$CODE"

# Account deletion.
request POST /rest/v1/rpc/delete_my_account "$A" '{}'
check "a learner deletes their account" "deleted" "$([[ $CODE == 200 || $CODE == 204 ]] && echo deleted || echo "$CODE $BODY")"
request POST '/auth/v1/token?grant_type=password' "" "{\"email\": \"learner-a@example.com\", \"password\": \"$PASSWORD\"}"
check "the deleted account can no longer sign in" "400" "$CODE"
agent GET 'agent-read?view=today' "$WRITE"
check "its agent tokens stop working with it" "401" "$CODE"
request POST '/auth/v1/token?grant_type=password' "" "{\"email\": \"learner-b@example.com\", \"password\": \"$PASSWORD\"}"
check "other accounts still sign in" "200" "$CODE"

rm -rf "$tmp"
if (( failures > 0 )); then
  echo "$failures API check(s) failed"
  exit 1
fi
echo "All API checks passed"
