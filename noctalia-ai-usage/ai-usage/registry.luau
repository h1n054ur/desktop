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
  groq = { name = "Groq", glyph = "microphone", color = "#F55036", models = {} },
}
