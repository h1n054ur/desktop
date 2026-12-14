# AI usage for the Noctalia bar

One bar pill for [Noctalia](https://github.com/noctalia-dev/noctalia) that shows how much of every AI plan you have left, one provider at a time, plus the [OpenCode](https://opencode.ai) agents running on each provider right now. A click opens a panel with every login under every provider.

![The pill on the bar](docs/bar.png)

The numbers come from a usage feed: one JSON file that your own server or gateway publishes behind a read token. The plugin draws whatever providers the feed lists, so a new provider shows up on the bar as soon as the feed has it, with no change to the plugin.

## What it shows

- **On the bar:** one slide per provider, tightest first: its icon, the percent used in its tightest window with a meter per window that fills as you use it (or the balance left), and the OpenCode agents running on it. Slides change every 8 seconds. Hovering pauses the cycle and the mouse wheel steps through slides by hand. A provider under 15% left, or with a login that is not healthy, turns red on its slide, and the cycle keeps going. Small dots show where you are in the cycle.
- **Hover:** every provider in one list, with its percent used, the window it comes from, the time to reset and the agents running on it.
- **Click:** a floating panel. Each provider lists every login with its plan, its status, every window with the percent used, the dollar value of the window when the feed has it, and the time to reset. Under the logins are the OpenCode sessions running on that provider, each lead session followed by its subagents. Tabs at the top narrow the panel to one provider.
- **Right-click or R in the panel:** read the feed again now.

Agents are counted from OpenCode's own service API: every running session, subagents included, by the model it runs on. The model patterns that tie a model to a provider live in [`ai-usage/registry.luau`](ai-usage/registry.luau), next to each provider's name, icon and colour. A provider the registry doesn't know still shows, with a generic icon.

## Install

```sh
noctalia msg plugins source add ai-usage git https://github.com/h1n054ur/noctalia-ai-usage
noctalia msg plugins enable hani/ai-usage
```

Write the feed's read token to `~/.config/ai-usage/token` (mode 600), then add the widget and the feed address to `~/.config/noctalia/config.toml`:

```toml
[widget.ai]
type = "hani/ai-usage:bar"

[plugin_settings."hani/ai-usage"]
feed_url = "https://your-gateway.example/v1/usage"

[bar.default]
start = [ "workspaces", "ai" ]
```

It needs `jq` and `curl` for the agent count, and the OpenCode background service (`opencode serve --service`) for agents to show. Without it the pill still shows usage.

## The feed

The plugin reads one JSON document over HTTPS with `Authorization: Bearer <token>`:

```json
{"version": 1, "generated_at_ms": 0, "providers": [
  {"id": "codex", "name": "Codex", "type": "subscription", "updated_at_ms": 0,
   "accounts": [{"id": "a1", "label": "de•••m@example.com", "plan": "Plus", "status": "healthy", "observed_at_ms": 0,
                 "windows": [{"id": "weekly", "label": "Weekly", "period_hours": 168, "remaining_percent": 48,
                              "reset_at_ms": 0, "capacity_usd": 46.7}]}]},
  {"id": "openrouter", "name": "OpenRouter", "type": "balance", "balance": {"remaining": 100, "limit": 100}},
  {"id": "groq", "name": "Groq", "type": "metered", "note": "spend in the console"},
  {"id": "free", "name": "Free models", "type": "free", "providers": [{"name": "nvidia", "models": 13}]}
]}
```

| `type` | On the bar | In the panel |
|---|---|---|
| `subscription` | percent used in the tightest window, pooled across logins | every login with every window |
| `balance` | money left | balance and limit |
| `metered` | only while agents run on it | its note |
| `free` | only while agents run on it | its providers and model counts |

A window with a `model` field (a per-model limit) shows in the panel only. A provider marked `stale: true` gets a badge in the panel.

## Icons

Provider marks in `ai-usage/icons/` are 48 px PNGs rendered from [Simple Icons](https://simpleicons.org) (CC0) in each brand's colour. Add one by dropping `<icon>.png` in that folder and naming it in the registry.

## Credits

The pooled reading, the panel layout and the poller design follow [subsy/noctalia-cliproxy-usage](https://github.com/subsy/noctalia-cliproxy-usage) (MIT).
