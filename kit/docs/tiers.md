# Model tiers

Agents name a tier, so one agent file serves every tool and a model change is one edit in `kit/tiers.json`. An agent may also name a kit model (`kit/models.json`) first, with the tier as its fallback.

| Tier       | Use it for                                                                            | Claude Code | Codex                                    | Gemini (Antigravity CLI) | Grok Build     |
| ---------- | ------------------------------------------------------------------------------------- | ----------- | ---------------------------------------- | ------------------------ | -------------- |
| `light`    | Chores: lookups and searches with a short answer (researcher), other mechanical jobs  | `haiku`     | Luna                                     | Helium                   | `grok-build`   |
| `standard` | Writing tests, implementing, orchestrating a build, manual testing, bug fixes          | `sonnet`    | Sol                                      | Neon                     | `grok-build`   |
| `strong`   | Planning, interviewing, reviewing                                                     | `opus`      | Sol with high reasoning effort            | Neon                     | `grok-build`   |
| `top`      | Design and rare complex cases                                                         | `fable`     | Astra                                    | Neon                     | `grok-build`   |
| `inherit`  | Whatever the session that starts it runs on                                           | `inherit`   | leave `model` unset                      | not documented           | not documented |

`kit/tiers.json` holds all four columns as tool, then tier, then `{"model": ..., "effort": ...}` or `{"family": ..., "effort": ...}`. All keys are optional: an empty cell leaves the model unset, so the agent follows its parent. `bin/doctor` checks every cell.

## No pinned versions

The kit never names a model version. Claude cells use the aliases, which always point at the newest release. Codex and Gemini have no aliases (Codex refused `sol`, `astra` and `luna` as model names on 22 Dec 2026), so their cells hold a vendor family (`"family": "sol"`) and `kit-bin/models/resolve-models` finds the newest ID of that family. It reads Codex's own model list (`~/.codex/models_cache.json`) and asks `agy models` for Gemini, then keeps the answer in `~/.config/agent-kit/resolved-models.json` on that machine. `kit-bin/models/tier` and `kit-bin/models/model` only read that file, so a call costs one file read. The Gemini lookup format is unverified (`agy` needs a sign-in), so Gemini cells may stay unset until checked once signed in.

- The `update-check` hook runs the lookup at session start, at most once every 7 days. It says nothing when no ID changed, and one line (`sol: <old ID> -> <new ID>`) when one did. `kit-bin/models/resolve-models` run by hand checks at once. `AGENT_KIT_MODEL_REFRESH=off` stops the hook's lookup.
- A lookup that fails (no sign-in, no network, no list) keeps the last known ID. A family with no known ID leaves the model unset, so the tool uses its own default, which is its newest. Codex reads the ID at call time through `kit-bin/models/tier` and `kit-bin/models/model`, so a new ID needs no `install`.
- Grok Build's `grok-build` has no version, so it stays a literal `model`.
- A new vendor family needs one edit: its name in `tiers.json`.

## Getting the model for a tier

`kit-bin/models/tier TIER [--tool claude|codex|gemini|grok] [--effort]` prints the model, or with `--effort` the reasoning effort, and prints nothing when the cell leaves it unset.

- Without `--tool` it reads `AGENT_KIT_TOOL`, then the running tool's markers: `CODEX_THREAD_ID` or `CODEX_SANDBOX` for Codex, `GROK_AGENT=1` or `GROK_SESSION_ID` for Grok, `CLAUDECODE=1` for Claude Code. A tool started from another inherits its markers too, so with more than one set, or none, it exits 2 and asks for `--tool`. `kit-bin/stages/loop` sets `AGENT_KIT_TOOL` for each session it starts.
- Claude Code: pass the printed model as `model:` in an Agent call.
- Codex: `codex exec -m "$(kit-bin/models/tier strong --tool codex)" -c model_reasoning_effort="$(kit-bin/models/tier strong --tool codex --effort)"`, leaving out `-c` when the effort is empty. Pass `--tool codex` when Claude Code starts Codex, or the resolver reads the Claude Code column. The three Codex IDs and the effort flag answered a live `codex exec` call on 21 Dec 2026.
- Gemini and Grok Build document no per-subagent model the kit can set, so a tier applies when the session starts: `agy --model "$(kit-bin/models/tier strong --tool gemini)"`, `grok -m "$(kit-bin/models/tier strong --tool grok)"`. Neither ID has been tried in a real session.
- Scripts source `bin/lib.sh` and call `tier_model` and `tier_effort`, which also read the older shape (a model string per cell) that older release copies hold.

## How each vendor splits its models

Checked on 2026-12-21 against the vendors' own pages. Check again before wiring a column, because model names change often.

- **Anthropic.** Four named families by size: Haiku, Sonnet, Opus and Fable, with the aliases `haiku`, `sonnet`, `opus` and `fable`. A subagent's `model` field also accepts a full model ID or `inherit` (code.claude.com/docs/en/sub-agents). The kit uses only the aliases, which always point at the newest version of a family, so a new release needs no edit here. Never pin a full ID in the kit; the current ones are listed at platform.claude.com/docs/en/about-claude/models/overview.
- **OpenAI.** Four families, not a size scheme: Astra for the hardest end-to-end work, Sol for everyday coding, Terra for writing, visual and computer-use work, Luna for high-volume summaries and extraction (learn.chatgpt.com/docs/models). `sol` is a family name and the kit stores it as such; the full ID comes from `kit-bin/models/resolve-models`. Old IDs get retired, which is why none is pinned. Codex sets a model per agent in its TOML (`model = "..."`, `model_reasoning_effort`) or with `[agents] default_subagent_model`. It has no `inherit` keyword; an unset model follows the parent (learn.chatgpt.com/docs/agent-configuration/subagents). Reasoning effort is a separate setting, so `strong` and `standard` share a model and differ by effort. That split is a choice made here, not an OpenAI tier.
- **Google.** The current Gemini generation has Carbon (strongest reasoning), Neon (frontier, faster) and Helium (high volume and parallel subagent work). `standard`, `strong` and `top` use Neon because it is the best Google model for now. Older Flash and Flash-Lite models remain (aistudio.google.com/docs/models). Gemini CLI is replaced by Antigravity CLI (`agy`). Consumer access to Gemini CLI ended on 18 June 2026. `agy models` lists the IDs and `--model` selects one. The docs show no per-subagent model field (antigravity.google/docs/models).
- **xAI.** Grok Build's config has `[models] default` and `[subagents.models]`, a map from subagent to model ID, with no list of accepted values (docs.grok.com/build/settings/reference). Only `grok-build` appears as an ID, so every tier maps to it until xAI documents more.
- **T3 Code.** It runs the agents installed on the machine and has no tier concept. Each agent's own model picker supplies the models, and unlisted IDs go under "Custom models" (T3 Code README). So the tier mapping stays in the kit's config for each tool, and T3 Code passes the chosen model through. T3 Code's provider docs, read on 21 Dec 2026, mention custom IDs only for OpenRouter and do not say how a model reaches Claude Code or Codex. That is not tested.

Every cell in the Codex, Gemini and Grok Build columns is a judgement. The vendors do not publish the five tiers used here.

## Rules

- Order: the kit model name an agent or skill asks for (`sonnet`, `opus`, `sol`), else its tier's model, else the session's model. `kit-bin/models/model NAME --tier TIER [--tool T] [--effort]` prints the first one that is available; `kit-bin/models/tier` does the tier step alone.
- Availability is declared, not probed (Claude Code has no command that lists models). A machine lists what it lacks in `~/.config/agent-kit/models-off` (or the file `AGENT_KIT_MODELS_OFF` names): one name per line, `#` comments and blank lines ignored. A line is a kit model name (`opus`, `sol`) or a resolved model (a full ID such as the one `kit-bin/models/model sol --tier strong --tool codex` prints); a kit name also turns off the model it resolves to in `models.json` for every tool, so `sol` alone stops the current Sol ID everywhere. A missing file means nothing is off.
- When the printed answer is empty, leave `model` out of the Agent call (or the flag out of the command): the work runs on the session's model. A skill that names a model or tier follows this rule.
- Kit skills are links, not renders, so a skill names a model or tier in its text and the session gets the answer from `kit-bin/models/model` or `kit-bin/models/tier` when it starts an agent. A skill's own frontmatter `model:` must be a name in `models.json` (`bin/doctor` checks it). Claude Code applies that line only when the owner types the skill, and the unavailable list does not reach it: when the model is unavailable, Claude Code decides the fallback. The main session's model follows the task size, as each project's workflow doc says.
- `bin/install` renders each agent for Claude Code with `tier:` and `model:` replaced by one `model:` line (the resolved model, or `inherit` when none is available), and an `effort:` line after it when the cell has one; `bin/doctor` re-renders and compares, so a changed tier, a changed unavailable list or a hand edit shows up. A Codex home gets the agent files as they are, through `kit-agents`.
