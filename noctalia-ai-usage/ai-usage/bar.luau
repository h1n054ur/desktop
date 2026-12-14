--!nonstrict
-- The pill: one slide per provider that has something to show, tightest first, cycling every cycle_seconds.
-- A slide is the provider's icon, its tightest window's percent used with a meter (or its balance), and the
-- OpenCode agents running on it right now. Hover pauses the cycle, the wheel steps through slides by hand.
-- A provider under warn_percent, or with a login that is not healthy, stops the cycle on itself in red.
local shared = require("./shared.luau")

local PANEL = "hani/ai-usage:panel"
local TICK_MS = 1000

local feed = noctalia.state.get("feed")
local feedError = noctalia.state.get("feed_error")
local agents = noctalia.state.get("agents") or {}
local index, hovered, manualUntil, nextSwap = 1, false, 0, 0

local function cfgNum(key, fallback) return tonumber(noctalia.getConfig(key)) or fallback end

-- Live agents per feed provider id, and whether any of them waits for you.
local function agentCounts()
  local counts, waiting = {}, {}
  for _, a in ipairs(agents) do
    local id = shared.providerForModel(a.model) or "other"
    counts[id] = (counts[id] or 0) + 1
    if a.waiting then waiting[id] = true end
  end
  return counts, waiting
end

local function slides(now)
  local warnAt = cfgNum("warn_percent", 15)
  local counts, waiting = agentCounts()
  local list = {}
  for _, p in ipairs(feed and feed.providers or {}) do
    local head = shared.headline(p, now, warnAt)
    local agentsHere = counts[p.id] or 0
    -- Free and metered providers have no meter: they get a slide only while agents run on them.
    if head.left ~= nil or head.balance ~= nil or agentsHere > 0 then
      list[#list + 1] = { provider = p, head = head, agents = agentsHere, waiting = waiting[p.id] == true }
    end
  end
  table.sort(list, function(a, b)
    local la, lb = a.head.left or 101, b.head.left or 101
    if la ~= lb then return la < lb end
    return a.agents > b.agents
  end)
  return list, warnAt
end

local function slideNode(s, warnAt, now, vertical)
  local info = shared.info(s.provider)
  local nodes = { shared.icon(s.provider, 16) }
  local head = s.head
  if head.left ~= nil then
    local color = head.unhealthy and "error" or shared.severity(head.left, warnAt, info.color)
    nodes[#nodes + 1] = ui.label({ text = `{100 - head.left}%`, fontSize = 11, fontWeight = "bold", color = color })
    if not vertical then
      local meters = {}
      for i, w in ipairs(head.pool or {}) do
        if i > 2 then break end
        meters[#meters + 1] = ui.progress({
          progress = (100 - w.left) / 100, fill = shared.severity(w.left, warnAt, info.color),
          track = "on_surface/0.14", width = 26, height = i == 1 and 4 or 2, radius = 2,
        })
      end
      if #meters == 0 then
        meters[1] = ui.progress({ progress = (100 - head.left) / 100, fill = color, track = "on_surface/0.14", width = 26, height = 4, radius = 2 })
      end
      nodes[#nodes + 1] = ui.column({ gap = 2, align = "center" }, meters)
    end
  elseif head.balance ~= nil then
    nodes[#nodes + 1] = ui.label({ text = shared.money(head.balance), fontSize = 11, fontWeight = "bold", color = info.color })
  end
  if s.agents > 0 then
    nodes[#nodes + 1] = ui.row({ gap = 2, align = "center" }, {
      ui.glyph({ name = s.waiting and "bell-ringing" or "point-filled", size = 11, color = s.waiting and "error" or info.color }),
      ui.label({ text = tostring(s.agents), fontSize = 11, color = s.waiting and "error" or "on_surface" }),
    })
  end
  return (vertical and ui.column or ui.row)({ key = "slide-" .. s.provider.id, gap = 4, align = "center" }, nodes)
end

-- Little dots under the slide: where we are in the cycle.
local function dots(count, current, vertical)
  if count < 2 then return nil end
  local list = {}
  for i = 1, count do
    list[#list + 1] = ui.box({ width = 3, height = 3, radius = 2, fill = i == current and "on_surface" or "on_surface/0.25" })
  end
  return (vertical and ui.row or ui.column)({ gap = 2, align = "center" }, list)
end

local function tooltip(list, now)
  local rows = {}
  for _, s in ipairs(list) do
    local name = shared.info(s.provider).name
    local head = s.head
    local value
    if head.left ~= nil then
      local reset = shared.countdown(head.resetAt, now)
      value = `{100 - head.left}% used` .. (head.label and ` ({head.label})` or "") .. (reset ~= "" and ` · {reset}` or "")
    elseif head.balance ~= nil then
      value = shared.money(head.balance) .. " left"
    else
      value = "no meter"
    end
    if s.agents > 0 then value = value .. ` · {s.agents} agent` .. (s.agents == 1 and "" or "s") end
    rows[#rows + 1] = { name, value }
  end
  if feedError then
    rows[#rows + 1] = { "Feed", noctalia.tr("error." .. feedError.kind, { status = feedError.detail or "" }) }
  end
  if feed and feed.fetched_at_ms then rows[#rows + 1] = { "Updated", shared.age(feed.fetched_at_ms, now) } end
  return rows
end

local function render()
  local now = noctalia.nowMs()
  local vertical = barWidget.isVertical()
  local list, warnAt = slides(now)

  if #list == 0 then
    barWidget.render(ui.row({ gap = 4, align = "center" }, {
      ui.glyph({ name = feedError and "plug-connected-x" or "gauge", size = 15, color = feedError and "error" or "on_surface_variant" }),
    }))
    barWidget.setTooltip(feedError and noctalia.tr("error." .. feedError.kind, { status = feedError.detail or "" })
      or noctalia.tr("tooltip.no_data"))
    return
  end

  -- A warning pins the pill to the worst provider (the list is sorted tightest first), unless the wheel moved it.
  local pinned = nil
  for i, s in ipairs(list) do
    if s.head.warn or s.waiting then pinned = i; break end
  end
  if index > #list then index = 1 end
  if pinned and now >= manualUntil then index = pinned end

  local children = { slideNode(list[index], warnAt, now, vertical) }
  local d = dots(#list, index, vertical)
  if d then children[#children + 1] = d end
  if feedError and feed then
    children[#children + 1] = ui.glyph({ name = "clock-exclamation", size = 11, color = "#FFC53D" })
  end
  barWidget.render((vertical and ui.column or ui.row)({ gap = 5, align = "center", onHover = "onPillHover" }, children))
  barWidget.setTooltip(tooltip(list, now))
end

function onPillHover(state) hovered = state == "true" end

function update()
  local now = noctalia.nowMs()
  if not hovered and now >= manualUntil and now >= nextSwap then
    index += 1
    nextSwap = now + cfgNum("cycle_seconds", 8) * 1000
  end
  render()
end

function onScroll(axis, steps, startsGesture)
  if axis ~= "vertical" or not startsGesture then return end
  local count = #slides(noctalia.nowMs())
  if count == 0 then return end
  index = ((index - 1 + (steps > 0 and 1 or -1)) % count) + 1
  manualUntil = noctalia.nowMs() + 30000
  render()
end

function onClick() noctalia.togglePanel(PANEL) end
function onRightClick() noctalia.state.set("refresh_request", { manual = true, at = noctalia.nowMs() }) end
function onIpc(ev) if ev == "click" then onClick() end end

noctalia.state.watch("feed", function(v) feed = v; render() end)
noctalia.state.watch("feed_error", function(v) feedError = v or nil; render() end)
noctalia.state.watch("agents", function(v) agents = v or {}; render() end)
noctalia.setUpdateInterval(TICK_MS)
nextSwap = noctalia.nowMs() + cfgNum("cycle_seconds", 8) * 1000
render()
