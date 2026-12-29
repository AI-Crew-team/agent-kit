# Item metadata

Every skill, agent and hook in the kit declares where it came from and whether it is shared.

| Field | Values | Meaning |
|---|---|---|
| `origin` | `own` | The kit's own item, the only value. No item names another author, repo or source, and no item carries upstream, attribution or copyright lines. |
| `licence` | `MIT` | The terms of the item. Everything in this repository is MIT. A skill in your own brain or copy may say `own` |
| `share` | `yes` or `no` | `yes` marks the item as public, and every item in this repository says it. `no` is for a skill of your own that you keep to yourself. `bin/public-docs` (in the kit's clone) reads it for the lists on the public pages, and the [skill lint](skill-lint.md) holds a shared skill to naming no tracker, code host, project of the owner or private word |
| `reviewed` | a date, `YYYY-MM-DD` (optional) | When the owner last reviewed the item and chose to keep it. `grep -L 'reviewed:' kit/skills/*/SKILL.md` lists the skills still to review |
| `tools` | a one-line list, such as `[claude, codex]` (skills only, optional) | Which other agents get the skill. `install --target codex` links only skills that list `codex`, and a typed-only one (`disable-model-invocation`) also needs `agents/openai.yaml` with `policy.allow_implicit_invocation: false`. `install --target grok` links only skills that list `grok`; Grok reads `disable-model-invocation` itself. `install --target antigravity` links only skills that list `antigravity`; Antigravity reads `disable-model-invocation` itself. Claude Code installs take every kit skill, with or without the key |

Where the fields go:

- **Skill** (`kit/skills/<name>/SKILL.md`): under `metadata:` in the frontmatter.

  ```yaml
  ---
  name: example
  description: …
  metadata:
    origin: own
    licence: MIT
    share: yes
  ---
  ```

- **Agent** (`kit/agents/<name>.md`): under `metadata:` in the frontmatter, as for a skill. An agent names a `tier:` (`light`, `standard`, `strong`, `top` or `inherit`) and may add a `model:` (a name in `kit/models.json`) that wins while it is available; install renders one model from the two (`docs/tiers.md`).

- **Hook** (`kit/hooks/<name>/`): a `meta.yaml` file with the same three keys at top level.

`kit/bin/doctor` fails an item that lacks `origin`, `licence` or `share`. Install takes an item whatever `share` says. `bin/public-docs` refuses a hook in its lists without `share: yes`, and lists a skill without it only when run with `--draft`.

## Tagging a skill for Codex, Grok or Antigravity

Before tagging a skill, read it for tools and paths only Claude Code has. A Codex home links the skill folder with no substitution, so `${CLAUDE_SKILL_DIR}` stays empty there; Grok fills it only when the person types the command, not when the model loads the skill. So a skill tagged `codex`, `grok` or `antigravity` says what to do when it is empty: use the folder that holds its `SKILL.md`.
