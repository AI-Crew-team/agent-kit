# Checklist

Use only the groups for signals you changed, plus "Always". For a one-line logging change, read "Always" and "Logs" and skip entries about code you did not touch. Report each entry you did not check, with the reason.

## Always

- [ ] Each new signal answers a written question.
- [ ] No new package or second logger arrived without the owner's yes.
- [ ] A caused fault was found by its identifier, and the line is quoted.
- [ ] Someone can explain that fault from telemetry alone.
- [ ] A search of the real output for the fake secret or test person you used finds nothing.

## Logs ([logging.md](logging.md))

- [ ] The event name is constant, and values are separate fields.
- [ ] Every line of the run has the identifier, also after a queue or an outgoing call.
- [ ] Two ways of starting the same work show different start values.
- [ ] One failure makes one error line, with its cause.
- [ ] The logger's sampling, redaction and error settings were read, not assumed.

## Metrics ([metrics.md](metrics.md))

- [ ] Test traffic creates the expected series with believable values and units.
- [ ] You can list every value of each label.
- [ ] A bucket boundary sits at the target latency.
- [ ] No panel, alert or recording rule still uses an old name.
- [ ] A short-lived job's metrics arrive after success and after failure.

## Service overview, if you changed one

- [ ] It shows failures, 99th percentile, traffic and saturation.
- [ ] Each outside service has its own failures and speed.
- [ ] It answers the written questions.
- [ ] It opens on the last few hours (1 to 6), not on a month.

## Traces ([tracing.md](tracing.md))

- [ ] One request can be followed from start to end with no gap, queues included.
- [ ] A trace identifier copied from a log line opens the matching trace.
- [ ] Attributes and exception messages were read for private data.
- [ ] The sampling setup matches what was promised about failures.
- [ ] Spans arrive from a process that exits at once.

## Alerts ([alerts-and-runbooks.md](alerts-and-runbooks.md))

- [ ] The alert was seen to fire and arrive, and its runbook link opens.
- [ ] The limit and waiting time have a stated source.
- [ ] It behaves as intended with little traffic and with no data.
- [ ] Any test rule is gone, and any changed limit is back.
