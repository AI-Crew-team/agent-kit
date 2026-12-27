# Budgets

`kit/budgets.json` holds the limits `bin/doctor` checks. Doctor can't run `/context` (it needs a signed-in session), so it measures offline proxies that move with it. Re-read `/context` by hand after `/clear` once a month; when a proxy and `/context` disagree, fix the limit here.

| Key | Measures | Set from |
|---|---|---|
| `global_rules_lines` | lines in `rules/AGENTS.global.md` | hard cap: every line must cite a failure it prevents |
| `global_rules_bytes` | bytes of the same file | about 100 bytes a line |
| `project_agents_bytes` | bytes of a project's `AGENTS.md` and `CLAUDE.md` (`--project`) | a starting value; change it to fit |
| `brain_index_bytes` | bytes of the brain's `index.md` (`--brain`) | read every session, so kept short |
| `skill_description_bytes` | total `description` bytes of the skills the model sees in a Claude Code profile: the profile's `skills/` plus enabled plugins' skills, minus `disable-model-invocation: true` | a starting value; your first reading plus about 10% |
| `enabled_plugins` | `enabledPlugins` set to true | a starting value; your own count |
| `mcp_servers` | user MCP servers in `.claude.json` plus enabled plugins that ship one | a starting value; your own count |

Built-in skills and MCP tool lists don't count: built-in skills aren't on disk, and MCP tools load on demand.
