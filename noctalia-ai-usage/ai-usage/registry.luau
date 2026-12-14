--!nonstrict
-- One entry per provider the usage feed can report, keyed by the feed's provider id. A provider missing here
-- still shows, with a generic glyph and the feed's own name, so a new connection never needs a code change.
--   name    display name (the feed's name wins when the entry has none)
--   icon    PNG in icons/ (48 px, brand colour); glyph is the Tabler fallback when the file is missing
--   color   accent for the provider's meters
--   models  Lua patterns matched against an OpenCode session's model id, so live agents count on the right provider
return {
  claude = { name = "Claude", icon = "claude", glyph = "asterisk", color = "#D97757", models = { "^claude%-" } },
  codex = { name = "Codex", icon = "codex", glyph = "brand-openai", color = "#E6E6E6", models = { "^gpt%-", "^codex" } },
  go = { name = "OpenCode Go", icon = "go", glyph = "terminal-2", color = "#C9D1D9", models = { "^go/" } },
  meta = { name = "Muse", icon = "muse", glyph = "brand-meta", color = "#0081FB", models = { "^muse" } },
  ["gemini-cli"] = { name = "Gemini", icon = "gemini", glyph = "brand-google", color = "#8E75B2", models = { "^gemini" } },
  antigravity = { name = "Antigravity", icon = "google", glyph = "brand-google", color = "#8E75B2", models = {} },
  openrouter = { name = "OpenRouter", icon = "openrouter", glyph = "route", color = "#A5B4FC", models = {} },
  groq = { name = "Groq", glyph = "microphone", color = "#F55036", models = {} },
  free = { name = "Free models", glyph = "gift", color = "#76B900", models = { "^free/", "^big%-pickle" } },
}
