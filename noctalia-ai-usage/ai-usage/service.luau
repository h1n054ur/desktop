--!nonstrict
-- The poller: the only entry that talks to the outside. Two jobs, published through noctalia.state:
--   "feed"    the usage feed (feed_url, Bearer token from token_file), every refresh_seconds. A failed read keeps
--             the last good feed and sets "feed_error" so the bar and panel can say how old it is.
--   "agents"  OpenCode sessions running right now (agents.sh), every few seconds.
-- The pill and panel only watch these keys and never fetch themselves.

local PLUGIN = noctalia.pluginDir()
local registry = require("./registry.luau")
local AGENTS_MS = 5000

local inflight, agentsPending = false, false
local lastFetch = 0

local function cfg(key, fallback)
  local v = noctalia.getConfig(key)
  if v == nil or v == "" then return fallback end
  return v
end

local function intervalMs() return math.max(30, tonumber(cfg("refresh_seconds", 60)) or 60) * 1000 end

local function readToken()
  local path = noctalia.string.trim(tostring(cfg("token_file", "")))
  if path == "" then return nil end
  local raw = noctalia.readFile(noctalia.expandPath(path))
  if raw == nil then return nil end
  local token = noctalia.string.trim(raw)
  return token ~= "" and token or nil
end

local function setError(kind, detail)
  noctalia.state.set("feed_error", kind and { kind = kind, detail = detail or "", at = noctalia.nowMs() } or false)
end

local function fetchFeed()
  if inflight then return end
  local url = noctalia.string.trim(tostring(cfg("feed_url", "")))
  if url == "" then setError("no_url"); return end
  local token = readToken()
  if token == nil then setError("no_token"); return end
  inflight, lastFetch = true, noctalia.nowMs()
  noctalia.state.set("feed_polling", true)
  local started = noctalia.http({
    url = url,
    headers = { "Accept: application/json", "User-Agent: noctalia-ai-usage/1.0", "Authorization: Bearer " .. token },
  }, function(res)
    inflight = false
    noctalia.state.set("feed_polling", false)
    local status = tonumber(res.status) or 0
    if not res.ok or status == 0 then return setError("unreachable") end
    if status == 401 or status == 403 then return setError("auth", tostring(status)) end
    if status ~= 200 then return setError("http", tostring(status)) end
    local body = noctalia.json.decode(res.body or "")
    if type(body) ~= "table" or type(body.providers) ~= "table" then return setError("bad_response") end
    local providers = {}
    for _, provider in ipairs(body.providers) do
      if registry[provider.id] then table.insert(providers, provider) end
    end
    body.providers = providers
    body.fetched_at_ms = noctalia.nowMs()
    noctalia.state.set("feed", body)
    setError(nil)
  end)
  if not started then
    inflight = false
    noctalia.state.set("feed_polling", false)
    setError("unreachable")
  end
end

local function pollAgents()
  if agentsPending then return end
  agentsPending = true
  local started = noctalia.runAsync({ PLUGIN .. "/agents.sh" }, function(r)
    agentsPending = false
    local list = r.exitCode == 0 and noctalia.json.decode(r.stdout or "") or nil
    if type(list) == "table" then
      noctalia.state.set("agents", list)
    else
      local detail = noctalia.string.trim(r.stderr or "")
      if detail ~= "" then noctalia.log(`ai-usage: agents ({r.exitCode}): {detail}`) end
    end
  end, 10000)
  if not started then agentsPending = false end
end

-- Panel open asks for a read (at most every 15 s); the refresh button and right-click force one.
noctalia.state.watch("refresh_request", function(v)
  if type(v) ~= "table" then return end
  if v.manual or noctalia.nowMs() - lastFetch > 15000 then fetchFeed() end
  pollAgents()
end)

function update()
  pollAgents()
  if noctalia.nowMs() - lastFetch >= intervalMs() then fetchFeed() end
end

function onConfigChanged() fetchFeed() end
function onResume() fetchFeed(); pollAgents() end
function onIpc(event) if event == "refresh" then fetchFeed(); pollAgents() end end

noctalia.setUpdateInterval(AGENTS_MS)
fetchFeed()
pollAgents()
