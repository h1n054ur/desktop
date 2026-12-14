--!nonstrict
-- Helpers shared by the poller, the bar pill and the panel: the provider registry, pooling and formatting.
local M = {}
local REGISTRY = require("./registry.luau")

local PLUGIN = noctalia.pluginDir()

-- ── Providers ───────────────────────────────────────────────────────────────

function M.info(provider)
  local entry = REGISTRY[provider.id] or {}
  return {
    name = entry.name or provider.name or provider.id,
    icon = entry.icon,
    glyph = entry.glyph or "server",
    color = entry.color or "primary",
  }
end

-- The provider's mark: its PNG from icons/ when there is one, else its glyph in the provider colour.
local iconCache = {}
function M.icon(provider, size)
  local info = M.info(provider)
  if info.icon then
    if iconCache[info.icon] == nil then
      iconCache[info.icon] = noctalia.fileExists(`{PLUGIN}/icons/{info.icon}.png`)
    end
    if iconCache[info.icon] then
      return ui.image({ path = `icons/{info.icon}.png`, width = size, height = size })
    end
  end
  return ui.glyph({ name = info.glyph, size = size, color = info.color })
end

-- Feed provider id for an OpenCode session's model, from the registry's model patterns. Unknown models
-- return nil and are listed in the panel under "Other".
function M.providerForModel(model)
  model = tostring(model or "")
  for id, entry in pairs(REGISTRY) do
    for _, pattern in ipairs(entry.models or {}) do
      if string.find(model, pattern) then return id end
    end
  end
  return nil
end

-- ── Windows and pooling ─────────────────────────────────────────────────────

-- Percent left in a window right now: a window whose reset has passed is full again, even though the feed
-- has not seen a request on that login since.
function M.left(window, now)
  if window.reset_at_ms and window.reset_at_ms <= now then return 100 end
  local left = tonumber(window.remaining_percent)
  if left == nil and tonumber(window.used_percent) then left = 100 - tonumber(window.used_percent) end
  if left == nil then return nil end
  return math.max(0, math.min(100, left))
end

local function healthy(account) return account.status == nil or account.status == "healthy" or account.status == "active" end
M.healthy = healthy

-- Pooled reading for a subscription provider: per window length (5 hours, weekly, monthly) the mean percent
-- left across its logins, which is the share of the whole pool left when the plans are the same size.
-- Per-model windows (Weekly Fable) stay in the panel. Returns the windows sorted tightest first.
function M.pool(provider, now)
  local slots, order = {}, {}
  for _, account in ipairs(provider.accounts or {}) do
    for _, w in ipairs(account.windows or {}) do
      local left = M.left(w, now)
      if left ~= nil and not w.model then
        local key = tostring(w.period_hours or w.id)
        local slot = slots[key]
        if slot == nil then
          slot = { label = w.label, hours = w.period_hours or 0, sum = 0, n = 0 }
          slots[key] = slot
          order[#order + 1] = key
        end
        slot.sum += left
        slot.n += 1
        if w.reset_at_ms and w.reset_at_ms > now and (slot.resetAt == nil or w.reset_at_ms < slot.resetAt) then
          slot.resetAt = w.reset_at_ms
        end
      end
    end
  end
  local list = {}
  for _, key in ipairs(order) do
    local s = slots[key]
    list[#list + 1] = { label = s.label, hours = s.hours, left = math.floor(s.sum / s.n + 0.5), resetAt = s.resetAt, accounts = s.n }
  end
  table.sort(list, function(a, b)
    if a.left ~= b.left then return a.left < b.left end
    return a.hours < b.hours
  end)
  return list
end

-- What a provider's slide leads with: { left = percent, label, resetAt } or a balance, plus whether it warns.
function M.headline(provider, now, warnAt)
  if provider.type == "subscription" then
    local pool = M.pool(provider, now)
    local tight = pool[1]
    local unhealthy = false
    for _, account in ipairs(provider.accounts or {}) do
      if not healthy(account) then unhealthy = true end
    end
    if tight == nil then return { unhealthy = unhealthy, warn = unhealthy } end
    return { left = tight.left, label = tight.label, resetAt = tight.resetAt, pool = pool, unhealthy = unhealthy,
      warn = unhealthy or tight.left < warnAt }
  elseif provider.type == "balance" then
    local b = provider.balance or {}
    local remaining = tonumber(b.remaining)
    local limit = tonumber(b.limit)
    local left = (remaining and limit and limit > 0) and math.floor(remaining / limit * 100 + 0.5) or nil
    return { balance = remaining, left = left, warn = left ~= nil and left < warnAt }
  elseif provider.type == "metered" and provider.metered then
    -- Groq: the month's estimated spend against the org spend limit.
    local used = tonumber(provider.metered.used_percent)
    if used == nil then return {} end
    local left = math.max(0, math.floor(100 - used + 0.5))
    return { left = left, label = "This month", warn = left < warnAt }
  end
  return {}
end

-- ── Formatting ──────────────────────────────────────────────────────────────

function M.countdown(target, now)
  if target == nil or target <= now then return "" end
  local minutes = math.floor((target - now) / 60000)
  if minutes < 1 then return "<1m" end
  if minutes < 60 then return `{minutes}m` end
  local hours = minutes // 60
  if hours < 24 then return `{hours}h {minutes % 60}m` end
  return `{hours // 24}d {hours % 24}h`
end

function M.age(since, now)
  if since == nil then return "" end
  local seconds = math.floor((now - since) / 1000)
  if seconds < 60 then return "just now" end
  local minutes = seconds // 60
  if minutes < 60 then return `{minutes}m ago` end
  local hours = minutes // 60
  if hours < 24 then return `{hours}h ago` end
  return `{hours // 24}d ago`
end

-- "$1,317.89"
function M.money(value)
  if value == nil then return "" end
  local whole = math.floor(value)
  local cents = math.floor((value - whole) * 100 + 0.5)
  if cents == 100 then whole += 1; cents = 0 end
  local s = tostring(whole)
  local out = ""
  while #s > 3 do
    out = "," .. string.sub(s, -3) .. out
    s = string.sub(s, 1, -4)
  end
  return "$" .. s .. out .. string.format(".%02d", cents)
end

-- Colour for percent left: red under warnAt, yellow under twice that, else the provider colour.
function M.severity(left, warnAt, color)
  if left == nil then return "on_surface_variant" end
  if left < warnAt then return "error" end
  if left < warnAt * 2 then return "#FFC53D" end
  return color or "primary"
end

return M
