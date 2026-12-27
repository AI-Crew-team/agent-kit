# Extra decisions when the text is a skill

Read this to decide who may start a skill, where shared facts go, or whether one skill should be two. For writing the skill itself, use `write-great-skill`.

## Invocation

A person can type the name of either sort below. The choice is whether an agent may also start it.

| | Agent may start it | Only a person starts it |
|---|---|---|
| Choose it when | The agent, or another skill, must reach it unaided | The moment to run it is a person's judgement: a release, a purchase, a message to a customer |
| Cost | Its description takes room in every session, and it can start at the wrong time | Someone must remember that it exists |
| Description | States the situations that should start it | One line telling a person what it does |
| Other skills | Can load it | Cannot load it |

Ask what happens if nobody types the name. If work goes wrong unnoticed, let the agent start it. If nothing is lost, leave it to a person.

An agent-startable skill needs no setting. For a person-only one, set each tool it supports:

- **Claude Code:** `disable-model-invocation: true` in the frontmatter. This also takes the description out of the agent's context. Typed as `/name`.
- **Codex:** ignores that field. Add `agents/openai.yaml` in the skill folder. Typed as `$name`.

  ```yaml
  policy:
    allow_implicit_invocation: false
  ```

- **Grok Build:** the same field as Claude Code, typed as `/name`.
- **Antigravity:** the same field as Claude Code, typed as `/name`. Its plugin guide documents the field but its general skills page does not, so try it once.

This setting controls who starts the skill. It does not limit what an agent can do without the skill, so a dangerous command still needs its own permission rule.

## Facts that several skills need

Put them in an ordinary document that each skill links to, or in an agent-startable skill if they also need to be found without a link. Two person-only skills can share only through the document, since neither can load the other.

## One skill or two

Split off a part when people ask for it in words of its own, or when another skill needs it alone, and that is worth one more permanent description. If the part is merely long, move it to a linked file.

If people lose track of the person-only skills, one more can list the rest with their uses. It can suggest a name to type, but it cannot start one.

## Done when

- You can name who starts the skill and what is lost if they do not.
- Each supported tool has its setting, and a request that fits the skill, sent in a fresh session, starts it only where you allowed that.
