# Logging

A log line describes one occurrence. Someone will search for it by field, so write a record, not a sentence.

## Shape of a line

Use a constant event name and put everything that varies in separate fields.

```ts
// Bad: no field to filter on, and every line has a different text.
logger.info(`Transcribed ${recordingId} with ${provider} in ${seconds}s`);

// Good: count by event, filter by provider, sort by duration.
logger.info({ recording_id: recordingId, provider, duration_s: seconds }, "recording_transcribed");
```

Put units in field names. Give a field the same name and type everywhere, or one search will miss half the lines. Pass objects as fields and never join them into text.

## Severity

Use the project's levels. If it defines none:

| Level | Write it when | What the reader does |
|---|---|---|
| `error` | A promise to the user is broken and a person may have to act | Looks into it |
| `warn` | The code absorbed a problem, such as a retry that then worked | Looks for a trend |
| `info` | A business event worth keeping | Uses it to rebuild the story |
| `debug` | Detail for a developer | Never sees it in production, where it is off |

A rejected user input is normal operation and not an error. If nobody would look into a line, it is not an `error`.

## One failure, one line

Log a failure where it is handled, with its cause attached. A layer that only passes it on adds context to the error and logs nothing. Otherwise one fault appears as four, and counts of errors are wrong.

## The execution identifier

Accept the identifier that arrives with a request, or create one. Return it to the caller, so a user's report can lead you to the lines. Jobs, commands and scripts create their own at the start.

An incoming value is untrusted text. Check its length and characters, and replace it if it fails. At a public edge, always create your own and record the caller's checked value in a separate field.

Set it once in context storage, so no function has to pass it along:

```ts
import { AsyncLocalStorage } from "node:async_hooks";
import { randomUUID } from "node:crypto";
import pino from "pino";

type StartedBy = "request" | "timer" | "manual_retry" | "command";
type Execution = { run_id: string; started_by: StartedBy };

const SAFE_ID = /^[A-Za-z0-9_-]{8,64}$/;
const SECRET_PATHS = ["authorization", "*.authorization", "api_key", "*.api_key"];
const execution = new AsyncLocalStorage<Execution>();

export const logger = pino({
  redact: SECRET_PATHS,
  mixin: () => ({ ...execution.getStore() }), // Added to every line.
});

export function runAs<T>(startedBy: StartedBy, incomingId: unknown, work: () => T): T {
  const accepted = typeof incomingId === "string" && SAFE_ID.test(incomingId);
  const run_id = accepted ? incomingId : randomUUID();
  return execution.run({ run_id, started_by: startedBy }, work);
}

export const currentExecution = () => execution.getStore();
```

Call `runAs` at each entry point: the request handler, the timer, the command's main function. Add the values from `currentExecution()` to every outgoing call and queued message. The consumer reads them back before its first line.

In Go, store the identifier in `context.Context`. In Python, use `contextvars`. The traps are listed under logger defaults.

## How the work began

The identifier groups the lines of one run. It does not say why the run exists. When a recording is transcribed twice, the reader needs to know whether a timer overlapped, a person pressed retry or someone ran the command.

Set `started_by` once at the entry point and pass it on, also through a queue. Do not work it out later from other fields such as a missing user, because the next caller will produce the same combination.

If the project uses Elastic Common Schema, do not call this field `source`. There `source.*` describes the sender of network traffic.

## Calls to other companies' services

Write one line per attempt with the service and operation, outcome, duration, attempt number, and the provider's own request identifier, which their support will ask for. Record the host and route pattern, not the full address. Shorten or drop identifiers that point at a person.

Add a line when retries are exhausted. A new retry, queue or remote call that logs nothing is a gap.

## Secrets

Choosing fields by name is the first barrier. The logger's redaction setting is the second, for mistakes. pino's `redact` covers only the paths you list, and they are case sensitive, so `Authorization` passes a rule for `authorization`. Test it with a fake secret.

Look closely at logged errors. An HTTP client's error can hold the request with its headers, and a database error can hold the row's values.

## Logger defaults to check

| Library | Default | What to do |
|---|---|---|
| pino | `Error` objects are serialised under `err` | Log `{ err: error }`, not `{ error }` |
| zap | The production preset samples: per second, after 100 lines with the same level and message, it keeps every 100th | Constant event names hit this. Set `Sampling` to `nil` in the config, or accept the loss in writing |
| zap | Lines may be buffered | Call `Sync()` before exit |
| `log/slog` | Values in the context are not added to lines | Write a handler that reads them, and call `InfoContext` or its siblings |
| loguru | `diagnose=True` prints variable values in error traces | Set `diagnose=False` in production |
| loguru | `serialize=True` nests bound fields under `record.extra` | Search by that path, or use a custom sink |
| Python `contextvars` | asyncio tasks copy the context. On standard builds a new thread starts with an empty one | Run the thread's work through `copy_context().run` |

## Volume and retention

Find out who pays for storage and how long lines stay. If retention is seven days, a monthly job's last run is already gone.

To cut volume, first replace several progress lines with one summary at the end. Then sample frequent successes, record the rate in a field, and keep every failure. If only a total is needed, use a metric.

## Signs of trouble

- A line you cannot tie to an execution
- Text joined from values, or the same fault logged at each layer
- A payload, header set or credential in output
