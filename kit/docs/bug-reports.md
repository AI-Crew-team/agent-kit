# Bug reports

`/report-bug` (Codex: `$report-bug`) reports a fault of agent-kit itself. It is not for faults in your own application. A security problem does not go through it: mail it as [SECURITY.md](https://github.com/AI-Crew-team/agent-kit/blob/main/SECURITY.md) says.

Nothing leaves your machine until you have seen the preview and said yes to it. The yes covers the text, the files, the address and the way it is sent. If one of them changes, you are asked again.

## What is sent

One mail to reports@ai-crew.dev with:

- the title, steps, expected and actual behaviour and impact
- the report ID, kit version, system and its release number, provider, terminal or T3, and native, WSL or remote
- the files you chose, if any

If you choose the session, its copy holds what you and the assistant wrote and the names of the tools called. Tool inputs, tool results, reasoning, instruction files and other injected text are left out. Over 1 MB the oldest part is cut. Only the current Claude Code or Codex session can be exported. In other clients, attach a file or an excerpt.

## What Discord sees

The team gets a notice with the title, impact, version, platform, provider, report ID and a restricted link to the mail. The steps, the other text and the attachments stay in the mailbox. For a mail you send by hand it says only `Report by email` and a number.

## Redaction and its limits

Text is redacted before it is stored in the draft and again before the preview: private key blocks, authorization headers, common token shapes, values assigned to key, token, secret and password names, secrets in URLs, email addresses, home folders, your user and host name, and IP addresses.

It works by pattern. It misses secrets of an unknown shape, names of people, clients and projects, and private facts written as plain text. It also removes some harmless words. Read the preview and the attached copies.

Images and other files that are not UTF-8 text are copied unchanged. You have to look at each and acknowledge it.

## Configuration

`report.json` in the kit:

| Key | Meaning |
|---|---|
| `address` | Where reports go |
| `endpoint` | The report service. Empty until it is deployed. `https` only (`http` for this machine) |
| `security_address` | Where security problems go |
| `max_files` | Most attachments in one report |
| `max_total_bytes` | Most bytes of attachments in all |

`~/.config/agent-kit/report.json` overrides single keys. `AGENT_KIT_REPORT_CONFIG` names another override file. Drafts live in `~/.local/state/agent-kit/reports/`, or in `AGENT_KIT_REPORTS_DIR`.

## Sending by hand

Without an endpoint, `send` writes `<ID>.eml` into the draft folder and says `not sent`. Open it in your mail program and send it. If the program cannot open it, write a mail with the previewed subject and text and attach the files from the draft's `attachments/` folder.

## When it is not confirmed

The draft is kept. Run the printed command again: it uses the same ID, so the service knows the report again and does not mail an accepted one twice. When the service breaks off between sending and noting it down, the team can get the same mail twice, with the same ID. Nothing is lost by that. A missing Discord notice is not a reason to send again.

## The command

`kit-bin/report/bug-report` with `new`, `edit`, `session-status`, `session`, `attach`, `detach`, `ack`, `preview`, `send`, `cancel` and `list`. The head of the script shows the arguments.

## Before the kit is installed

When installing fails, mail reports@ai-crew.dev yourself. Say which system and version you use, what you typed and what it printed. Leave out passwords, keys and private files.
