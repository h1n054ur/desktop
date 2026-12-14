#!/bin/sh
# agents.sh: OpenCode sessions running right now, as one JSON array on stdout:
# [{id, title, agent, provider, model, parent, root, waiting}]
#
# Every running session counts, subagents included (parent is their parent session id, root the top one), so
# three workers on Opus count as three on the Claude slide. The model is the session's own (Session.Info.model),
# which is what the gateway is billed on.
#
# Read-only, from the OpenCode background service's HTTP API (the server `opencode api` talks to):
#   GET /api/session/active            sessions running right now
#   GET /api/session/ID                each one's title, agent, model and parent
#   GET /api/permission/request        pending permission requests, per directory -> waiting
#   GET /api/form                      pending questions, per directory           -> waiting
# The service writes its URL and password to ~/.local/state/opencode/service.json. The password goes to curl
# in a config on stdin (never on a command line) and is not printed. No service running prints [].

state=${XDG_STATE_HOME:-$HOME/.local/state}/opencode/service.json
[ -r "$state" ] || { echo '[]'; exit 0; }
spid=$(jq -r '.pid // empty' "$state" 2>/dev/null)
if [ -z "$spid" ] || ! kill -0 "$spid" 2>/dev/null; then echo '[]'; exit 0; fi

# get PATH [DIRECTORY]: GET a service path, scoped to DIRECTORY when given (x-opencode-directory).
get() {
  jq -r --arg p "$1" --arg d "${2:-}" '
    "user = \("opencode:\(.password)" | tojson)",
    "url = \("\(.url)\($p)" | tojson)",
    (if $d != "" then "header = \("x-opencode-directory: \($d)" | tojson)" else empty end)' "$state" \
    | curl -sf --max-time 5 -K -
}

active=$(get /api/session/active) || { echo 'opencode: active sessions failed' >&2; exit 1; }

sessions=$(printf '%s' "$active" | jq -r '.data | keys[]' | while IFS= read -r sid; do
  get "/api/session/$sid" | jq -c '.data | {id, title: (.title // "Untitled"), agent: (.agent // ""),
    provider: (.model.providerID // ""), model: (.model.id // ""), parent: .parentID,
    dir: .location.directory}'
done | jq -sc .)

# Root of each session: walk parentID up through the running set, then through the API (3 levels at most).
sessions=$(printf '%s' "$sessions" | jq -c '.[]' | while IFS= read -r s; do
  root=$(printf '%s' "$s" | jq -r '.id')
  parent=$(printf '%s' "$s" | jq -r '.parent // empty')
  n=0
  while [ -n "$parent" ] && [ $n -lt 3 ]; do
    root=$parent
    parent=$(get "/api/session/$parent" | jq -r '.data.parentID // empty')
    n=$((n + 1))
  done
  printf '%s' "$s" | jq -c --arg r "$root" '.root = $r'
done | jq -sc .)

dirs=$(printf '%s' "$sessions" | jq -r '[.[].dir | select(. != null)] | unique | .[]')
pending=$(printf '%s\n' "$dirs" | while IFS= read -r d; do
  [ -n "$d" ] || continue
  get /api/permission/request "$d" | jq -c '.data[]? | .sessionID'
  get /api/form "$d" | jq -c '.data[]? | .sessionID'
done | jq -sc .)

printf '%s' "$sessions" | jq -c --argjson p "$pending" 'map(. as $s | del(.dir) + {waiting: ($p | index($s.id) != null)})'
