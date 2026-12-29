---
name: observability
description: "Add logs, metrics, traces and alerts that explain a fault later, in the way the project already does it. Use when adding or changing any of these signals, choosing a logger or logging setup for a new project, or recording a telemetry decision. Not for diagnosing a live fault or profiling slowness."
metadata:
  origin: own
  licence: MIT
  share: yes
  tools: [claude, codex, antigravity, grok]
---

# Observability

Telemetry is for a person who has to explain a fault they did not see, in code they may not know. Write each signal for that reader.

A fault or slowness that exists now belongs to `diagnosing-bugs`. Deployment, production checks and rollback belong to the project's `/release`.

## 1. Learn what the project has

Look in this order: decision records and docs, then imports and the dependency list, then configuration of monitoring tools.

Done when you can name the logger, where its output lands, and what receives metrics, traces and alerts. "None" is a valid answer for each.

The project's choice outranks this skill, down to field names and missing severity levels. Never add a second logger next to the present one.

If the project has made no choice, propose one:

1. Prefer what the code already depends on, then what the language ships.
2. Leave out a metrics or trace backend unless a question from step 2 needs it. For a command-line tool or a solo project, structured logs with a run identifier may be all it ever needs.
3. Name each new package and the reason, and wait for the owner's yes.
4. Record the outcome as an ADR with the `domain-modeling` skill.

## 2. Write the questions, then pick signals

Write two to four questions a person would ask when this feature misbehaves. "Is it working?" is too vague to answer. "Which recordings failed to transcribe last night, and did the provider or our code fail?" tells you the event, the fields and the outcome values. For a small change, one question is enough.

| The question is about | Signal | Cost grows with | Read before writing |
|---|---|---|---|
| What happened to this one item or run | Log | Traffic | [logging.md](references/logging.md) |
| How many, how often, how fast, how full | Metric | Number of series, not traffic | [metrics.md](references/metrics.md) |
| Where the time went across services or later steps | Trace | Traffic times sampling rate | [tracing.md](references/tracing.md) |
| Whether a person must act | Alert | Human attention | [alerts-and-runbooks.md](references/alerts-and-runbooks.md) |

Tie each new signal to a question and drop any signal without one. If an existing signal already answers it, add nothing. Open only the references for the signals you use.

The samples illustrate an idea and do not prescribe a library. Confirm the calls in the documentation for the version the project has installed.

## 3. Rules for every signal

- **Private data.** Choose the fields to record by name. Never record a whole payload, and keep secrets, credentials and full personal data out. Error messages, addresses with query strings and database statements carry them too.
- **One identifier per execution.** A web request, scheduled job, command or script each needs one, on all of its output.
- **How the work began.** If one log is fed by several ways of starting the same work, record which one at the start and carry it with the identifier.
- **Labels.** The possible values of a metric label are few and known in advance.
- **Names are an interface.** Panels and alert rules depend on a metric's name and labels. Search for their users before a change.
- **OpenTelemetry logs.** Their maturity differs by language. Check it before you choose them.

## 4. Prove it

1. Cause a fault on the new path, on your machine or in a test environment. A stopped dependency or a rejected input is better than a hand-written log call, because it runs the real path.
2. Start from the identifier alone and find the fault in the output. Quote that line in your report.
3. Read the nested values. `[object Object]` or a Python object address means data was turned into text.
4. Answer each question from step 2 using only the telemetry. If you had to open the code, a field is missing.
5. Go through the groups of [checklist.md](references/checklist.md) that match the changed signals.

Change a live alert only with the owner's agreement.

Done when the quoted output answers the questions, and the report names every check you did not do.

## Gotchas

- You add a familiar logger because the present one looks odd. Now half the lines lack the identifier. Use the present one, or propose a migration.
- A tracing package slips in as part of a "logging change". It is a new dependency and needs a yes.
- Tests pass, so the output is never read. A logger can drop fields, nest them or hide the level without failing a test.
- You record everything in case it helps. Extra volume costs money and hides the line that matters.
- Telemetry left for after the first incident cannot explain that incident. Add it with the feature.
