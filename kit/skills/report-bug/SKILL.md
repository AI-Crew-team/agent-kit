---
name: report-bug
description: "Report a fault of agent-kit itself to its team: collects the facts, previews the exact mail and sends it only after your yes."
disable-model-invocation: true
metadata:
  origin: own
  licence: MIT
  share: yes
  tools: [claude, codex, grok, antigravity]
---

# Report a bug in agent-kit

For a fault of agent-kit itself: a skill, hook, command or installer of the kit. A fault of the person's own application belongs in that project; say so and stop. A security problem (a way to leak secrets, run code or get around approval) never goes through this command: tell the person to mail it to reports@ai-crew.dev, as the kit's `SECURITY.md` says, and stop.

`bug-report` below is `kit-bin/report/bug-report` in the agent config folder (`kit-bin` links there). On Windows, without a Bash tool, run it with the command in the `## Windows` section of the profile's instructions, with `report/bug-report` as the tool.

Codex starts this with `$report-bug`; the config folder is `${CODEX_HOME:-$HOME/.codex}`. In Grok it is `${GROK_HOME:-$HOME/.grok}`, and you type `/report-bug`.

## Steps

1. **Collect.** Take what the person and this session already say: a short title, steps to reproduce, expected, actual, and impact (`blocks`, `major` or `minor`). Ask only for what is missing, in one message. Kit version, system, surface and runtime are detected; pass `--provider claude|codex|grok|antigravity|other` for the client you are. Keep project source, account names, private folders, logs and transcript excerpts out of these texts. Send them as JSON on stdin, through a quoted heredoc or a file, never as arguments:

   ```bash
   kit-bin/report/bug-report new --provider claude <<'JSON'
   {"title": "...", "steps": "...", "expected": "...", "actual": "...", "impact": "minor"}
   JSON
   ```

   Done when it printed `id: AK-...` and each `missing:` line is filled with `bug-report edit <id>` or the person said to leave it.

2. **Ask about attachments**, once, in one question that allows several answers: a redacted copy of this session, context files (logs, screenshots), other files, or nothing. Run `bug-report session-status --provider <yours>` first and put its result in the question: the number of messages, or why the session is unavailable (then offer a file or excerpt the person picks).
   - Session: `bug-report session <id>`. It holds what was written and the tool names, not tool inputs or results.
   - Files: `bug-report attach <id> <file> [--name <name>]`, only files the person named. Never attach a file because the session mentions it, and never another session's transcript.
   - A `manual:` line means the file could not be redacted. Ask the person to open the printed path and look. Run `bug-report ack <id> <name>` only after they say it is fine.

   Done when every chosen item is attached and each refusal was told to the person.

3. **Preview.** `bug-report preview <id>`. Put its whole output in your reply in a code block, unshortened: the person does not see tool output. Say that automatic redaction can miss things, that the attached copies are at the printed paths, and that only the lines under `Discord sees:` reach the team chat. Then ask: send, change or cancel.
   - Change text: `bug-report edit <id>` with the fields as JSON on stdin. Remove a file: `bug-report detach <id> <name>`. Then preview again.
   - Cancel: `bug-report cancel <id>`, say nothing was sent, stop.

   Done when the person has answered this preview.

4. **Send** only after a yes to the last preview shown, with its digest: `bug-report send <id> --confirm <digest>`. After any change to the draft, show a new preview and get a new yes. A yes given before the preview does not count.

5. **Report what the tool said**, nothing more:

   | Exit | Say |
   |---|---|
   | 0 `accepted:` or `already accepted:` | The service accepted it, with the ID |
   | 4 `not confirmed` | Not confirmed; the draft is kept; give the printed reason and retry command |
   | 5 `not sent` | Not sent; give the mail file path, the address and how to send it by hand |
   | 1 | Refused or changed; give the line it printed |

   Done when the report is accepted or cancelled, or the person knows the draft is saved and how to finish it.

## Gotchas

- "Sent" and "delivered" are words the tool never says for a report; neither do you.
- A missing chat notice is not a reason to send again: the mail is what counts.
- Retry with the same ID. A second `new` for the same fault makes a second report.
