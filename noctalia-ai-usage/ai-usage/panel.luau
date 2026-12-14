--!nonstrict
-- The panel: every provider in the feed with every login under it, laid out like the Oh-My-CPA quota page
-- (account, plan, status, each window with percent used, the dollar value of the window and its reset), then
-- the last day's use per gateway key, then the OpenCode agents running right now on that provider. The filter
-- buttons narrow it to one provider.
local shared = require("./shared.luau")

local STALE_MS = 60 * 60 * 1000 -- a login's reading older than this is flagged (idle logins keep their last one)

local isOpen = false
local filter = "all"

local function cfgNum(key, fallback) return tonumber(noctalia.getConfig(key)) or fallback end

local function muted(text, size)
  return ui.label({ text = text, fontSize = size or 11, color = "on_surface_variant", maxLines = 1 })
end

local function badge(text, color)
  return ui.row({ paddingH = 6, paddingV = 1, radius = 6, fill = "on_surface/0.08", align = "center" }, {
    ui.label({ text = text, fontSize = 10, color = color or "on_surface_variant" }),
  })
end

local function windowRow(w, warnAt, color, now, key)
  local left = shared.left(w, now)
  local value = {}
  if w.capacity_usd then value[#value + 1] = "≈ " .. shared.money(w.capacity_usd) end
  local reset = shared.countdown(w.reset_at_ms, now)
  if reset ~= "" then value[#value + 1] = reset end
  local rows = {
    ui.row({ gap = 8, align = "center" }, {
      ui.label({ text = w.label or w.id or "", fontSize = 12, flexGrow = 1, maxLines = 1 }),
      ui.label({ text = left and `{100 - left}% used` or "no reading", fontSize = 12, fontWeight = "bold",
        color = shared.severity(left, warnAt, color) }),
    }),
    ui.progress({ progress = left and (100 - left) / 100 or 0, fill = shared.severity(left, warnAt, color), track = "on_surface/0.10",
      radius = 3, height = 5 }),
  }
  if #value > 0 then rows[#rows + 1] = muted(table.concat(value, "   ·   ")) end
  return ui.column({ key = key, gap = 3 }, rows)
end

local function accountCard(provider, account, warnAt, now)
  local info = shared.info(provider)
  local ok = shared.healthy(account)
  local header = {
    ui.label({ text = account.label or account.id or "account", fontWeight = "bold", fontSize = 13, flexGrow = 1, maxLines = 1 }),
  }
  if account.plan then header[#header + 1] = badge(account.plan, info.color) end
  header[#header + 1] = badge(ok and "Healthy" or tostring(account.status or "unknown"), ok and "#39ff14" or "error")

  local rows = { ui.row({ gap = 6, align = "center" }, header) }
  for i, w in ipairs(account.windows or {}) do
    rows[#rows + 1] = windowRow(w, warnAt, info.color, now, `{account.id}-{i}`)
  end
  if #(account.windows or {}) == 0 then
    rows[#rows + 1] = muted("No quota reading yet")
  elseif account.observed_at_ms and now - account.observed_at_ms > STALE_MS then
    rows[#rows + 1] = muted("Reading from " .. shared.age(account.observed_at_ms, now))
  end
  return ui.column({ key = "acct-" .. provider.id .. "-" .. tostring(account.id), gap = 8, padding = 12, radius = 10,
    fill = "surface_container/0.6", border = ok and "outline_variant/0.5" or "error/0.6", borderWidth = 1 }, rows)
end

local function agentRows(list)
  -- Leads first, each followed by its subagents.
  local rows, byRoot = {}, {}
  for _, a in ipairs(list) do
    byRoot[a.root or a.id] = byRoot[a.root or a.id] or {}
    table.insert(byRoot[a.root or a.id], a)
  end
  for _, group in pairs(byRoot) do
    table.sort(group, function(a, b) return (a.parent == nil) and (b.parent ~= nil) end)
    for _, a in ipairs(group) do
      local sub = a.parent ~= nil
      rows[#rows + 1] = ui.row({ key = "agent-" .. a.id, gap = 6, align = "center", paddingH = sub and 14 or 0 }, {
        ui.glyph({ name = a.waiting and "bell-ringing" or (sub and "corner-down-right" or "point-filled"), size = 12,
          color = a.waiting and "error" or "on_surface_variant" }),
        ui.label({ text = a.title or "Untitled", fontSize = 12, flexGrow = 1, maxLines = 1 }),
        muted(`{a.agent ~= "" and a.agent or "agent"} · {a.model}`),
      })
    end
  end
  return rows
end

local KEYS_SHOWN = 4 -- callers listed per provider, busiest first

local function tokens(n)
  n = tonumber(n) or 0
  if n >= 1e9 then return string.format("%.1fB", n / 1e9) end
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e3 then return `{math.floor(n / 1e3 + 0.5)}k` end
  return tostring(n)
end

-- The last day's requests, tokens and cost on this provider, then who made them, by gateway key.
local function usageBlock(provider, color)
  local u = provider.usage
  if u == nil then return nil end
  local line = `Last 24h · {u.requests_24h or 0} requests · {tokens(u.tokens_24h)} tokens · ≈ {shared.money(tonumber(u.usd_24h) or 0)}`
  if (u.failures_24h or 0) > 0 then line ..= ` · {u.failures_24h} failed` end
  local rows = { muted(line, 11) }
  local most = 1
  for _, r in ipairs(u.by_key or {}) do most = math.max(most, tonumber(r.requests_24h) or 0) end
  local rest = {}
  for i, r in ipairs(u.by_key or {}) do
    if i > KEYS_SHOWN then
      rest[#rest + 1] = `{r.key} {r.requests_24h}`
    else
      local detail = `{r.requests_24h} req · ≈ {shared.money(tonumber(r.usd_24h) or 0)}`
      if (r.requests_1h or 0) > 0 then detail ..= ` · {r.requests_1h} this hour` end
      rows[#rows + 1] = ui.column({ key = `key-{provider.id}-{r.key}`, gap = 2 }, {
        ui.row({ gap = 8, align = "center" }, {
          ui.label({ text = r.key, fontSize = 12, flexGrow = 1, maxLines = 1 }),
          muted(detail),
        }),
        ui.progress({ progress = (tonumber(r.requests_24h) or 0) / most, fill = color, track = "on_surface/0.06", radius = 2, height = 3 }),
      })
    end
  end
  if #rest > 0 then rows[#rows + 1] = muted("+ " .. table.concat(rest, ", ")) end
  return ui.column({ key = "usage-" .. provider.id, gap = 5, padding = 12, radius = 10, fill = "surface_container/0.4" }, rows)
end

-- Groq: the month's estimated spend against the org limit, then minutes per project.
local function meteredBlock(provider, warnAt, color, now)
  local m = provider.metered
  if m == nil then return nil end
  local rows = { windowRow({ label = "This month", used_percent = m.used_percent }, warnAt, color, now, "groq-month") }
  for _, g in ipairs(provider.projects or {}) do
    rows[#rows + 1] = ui.row({ key = "groq-" .. g.name, gap = 8, align = "center" }, {
      ui.label({ text = g.name, fontSize = 12, flexGrow = 1 }),
      muted(`{g.minutes_month} min · {g.requests_month} req · ≈ {shared.money(tonumber(g.usd_month) or 0)} · today {g.minutes_24h} min`),
    })
  end
  if #(provider.projects or {}) == 0 then rows[#rows + 1] = muted("No transcriptions this month") end
  return ui.column({ key = "metered-" .. provider.id, gap = 6, padding = 12, radius = 10, fill = "surface_container/0.6" }, rows)
end

local function summary(provider, warnAt, now)
  local head = shared.headline(provider, now, warnAt)
  if provider.type == "subscription" then
    local parts = {}
    for _, w in ipairs(head.pool or {}) do parts[#parts + 1] = `{w.label} {100 - w.left}% used` end
    return table.concat(parts, "  ·  ")
  elseif provider.type == "balance" then
    local b = provider.balance or {}
    if b.remaining == nil then return "" end
    return shared.money(tonumber(b.remaining)) .. (b.limit and (" of " .. shared.money(tonumber(b.limit))) or "") .. " left"
  elseif provider.type == "metered" then
    local m = provider.metered
    if m then return `{shared.money(tonumber(m.spend_usd) or 0)} of {shared.money(tonumber(m.limit_usd) or 0)} this month · {provider.note or ""}` end
    return provider.note or ""
  elseif provider.type == "free" then
    local n, req = 0, 0
    for _, p in ipairs(provider.providers or {}) do
      n += tonumber(p.models) or 0
      req += tonumber(p.requests_24h) or 0
    end
    return `{#(provider.providers or {})} providers · {n} models · {req} requests today`
  end
  return ""
end

local function providerSection(provider, agentsHere, warnAt, now)
  local info = shared.info(provider)
  local count = #(provider.accounts or {})
  local title = { shared.icon(provider, 20), ui.label({ text = info.name, fontSize = 15, fontWeight = "bold" }) }
  if count > 0 then title[#title + 1] = badge(tostring(count)) end
  if #agentsHere > 0 then title[#title + 1] = badge(`{#agentsHere} running`, info.color) end
  if provider.stale then title[#title + 1] = badge("stale", "#FFC53D") end
  -- The summary gets its own line: next to the title it ran off the panel with three windows.
  local children = { ui.row({ gap = 8, align = "center" }, title) }
  local line = summary(provider, warnAt, now)
  if line ~= "" then children[#children + 1] = muted(line, 12) end
  for _, account in ipairs(provider.accounts or {}) do
    children[#children + 1] = accountCard(provider, account, warnAt, now)
  end
  local metered = meteredBlock(provider, warnAt, info.color, now)
  if metered then children[#children + 1] = metered end
  local usage = usageBlock(provider, info.color)
  if usage then children[#children + 1] = usage end
  if provider.type == "free" then
    for _, p in ipairs(provider.providers or {}) do
      local detail = `{p.models} models · {p.requests_24h or 0} today`
      if (p.failures_24h or 0) > 0 then detail ..= ` · {p.failures_24h} failed` end
      local who = {}
      for _, k in ipairs(p.by_key or {}) do who[#who + 1] = `{k.key} {k.requests_24h}` end
      if #who > 0 then detail ..= " · " .. table.concat(who, ", ") end
      children[#children + 1] = ui.row({ key = "free-" .. tostring(p.name), gap = 8, paddingH = 4 }, {
        ui.label({ text = p.name or "", fontSize = 12, flexGrow = 1, color = p.disabled and "on_surface_variant" or nil }),
        ui.label({ text = detail, fontSize = 11, maxLines = 1, color = (p.failures_24h or 0) > 0 and "#FFC53D" or "on_surface_variant" }),
      })
    end
  end
  if #agentsHere > 0 then
    local rows = agentRows(agentsHere)
    children[#children + 1] = ui.column({ gap = 4, paddingH = 4 }, rows)
  end
  return ui.column({ key = "prov-" .. provider.id, gap = 8 }, children)
end

local function render()
  if not isOpen then return end
  local feed = noctalia.state.get("feed")
  local err = noctalia.state.get("feed_error")
  local agents = noctalia.state.get("agents") or {}
  local polling = noctalia.state.get("feed_polling") == true
  local warnAt = cfgNum("warn_percent", 15)
  local now = noctalia.nowMs()

  local byProvider, other = {}, {}
  for _, a in ipairs(agents) do
    local id = shared.providerForModel(a.model)
    if id then
      byProvider[id] = byProvider[id] or {}
      table.insert(byProvider[id], a)
    else
      other[#other + 1] = a
    end
  end

  local providers = feed and feed.providers or {}
  local tabs = { ui.row({ key = "tab-all", paddingH = 8, paddingV = 4, radius = 8, align = "center",
    fill = filter == "all" and "primary/0.25" or "on_surface/0.04", onClick = function() filter = "all"; render() end }, {
    ui.label({ text = "All", fontSize = 11 }),
  }) }
  for _, p in ipairs(providers) do
    do
      -- Noctalia 5.4 buttons take only glyph names, so a provider tab is a clickable row with its icon.
      local selected = filter == p.id
      tabs[#tabs + 1] = ui.row({ key = "tab-" .. p.id, gap = 4, align = "center", paddingH = 8, paddingV = 4, radius = 8,
        fill = selected and "primary/0.25" or "on_surface/0.04", tooltip = shared.info(p).name,
        onClick = function() filter = p.id; render() end }, {
        shared.icon(p, 14),
        -- Names only while they fit; past four tabs only the picked one keeps its name.
        (#providers <= 4 or selected) and ui.label({ text = shared.info(p).name, fontSize = 11 }) or nil,
      })
    end
  end

  local sections = {}
  for _, p in ipairs(providers) do
    if filter == "all" or filter == p.id then
      sections[#sections + 1] = providerSection(p, byProvider[p.id] or {}, warnAt, now)
    end
  end
  if filter == "all" and #other > 0 then
    sections[#sections + 1] = ui.column({ key = "prov-other", gap = 6 }, {
      ui.row({ gap = 8, align = "center" }, { ui.glyph({ name = "cpu", size = 18 }), ui.label({ text = "Other models", fontSize = 15, fontWeight = "bold" }) }),
      ui.column({ gap = 4 }, agentRows(other)),
    })
  end
  if #sections == 0 then sections[1] = muted(noctalia.tr("tooltip.no_data"), 12) end

  local status
  if err then
    status = ui.label({ text = noctalia.tr("error." .. err.kind, { status = err.detail or "" }), fontSize = 11, color = "error", maxLines = 2 })
  else
    status = muted(`Updated {feed and shared.age(feed.fetched_at_ms, now) or "never"} · {#agents} agent` .. (#agents == 1 and "" or "s") .. " running")
  end

  -- flexGrow fills the panel, so the list scrolls inside it instead of running off the bottom.
  panel.render(ui.column({ gap = 10, padding = 14, flexGrow = 1 }, {
    ui.row({ gap = 8, align = "center" }, {
      ui.label({ text = "AI usage", fontSize = 16, fontWeight = "bold", color = "primary", flexGrow = 1 }),
      ui.button({ glyph = "refresh", variant = "ghost", controlSize = "sm", enabled = not polling, tooltip = "Refresh (R)", onClick = "onRefresh" }),
      ui.button({ glyph = "x", variant = "ghost", controlSize = "sm", onClick = "onCloseClicked" }),
    }),
    ui.row({ gap = 4, align = "center" }, tabs),
    ui.scroll({ gap = 16, flexGrow = 1 }, sections),
    status,
  }))
end

noctalia.state.watch("feed", render)
noctalia.state.watch("feed_error", render)
noctalia.state.watch("agents", render)
noctalia.state.watch("feed_polling", render)

function onOpen()
  isOpen = true
  noctalia.state.set("refresh_request", { manual = false, at = noctalia.nowMs() })
  render()
end
function onClose() isOpen = false end
function onRefresh() noctalia.state.set("refresh_request", { manual = true, at = noctalia.nowMs() }) end
function onCloseClicked() panel.close() end
function onKey(chord, pressed) if chord == "r" and pressed then onRefresh() end end
function update() render() end
noctalia.setUpdateInterval(30000)
