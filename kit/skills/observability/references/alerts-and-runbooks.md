# Alerts and runbooks

This applies only if the project has something that can send an alert. An alert asks a person to stop what they are doing, so it needs a stronger reason than a chart does.

## Alert on what users notice

| Users notice, so alert | Internal, so use a dashboard |
|---|---|
| Uploads fail | Processor at 90 percent |
| Search takes over two seconds | Memory use is growing |
| Transcripts arrive hours late | Queue has 5,000 items |

Internal conditions are often harmless: a busy processor may be doing good work. They also miss faults that nobody foresaw, while "uploads fail" catches any cause.

The exception is a limit with a known date. A disk that will be full in two days or a certificate that is about to expire deserves a ticket, because someone can act before users notice.

## Conditions for each alert

- **An action exists.** Write down what the person will do. If the answer is "watch it", remove the alert.
- **It links to a runbook.**
- **Its limit and waiting time have a source**, either a service objective or past data. Run the rule over the last few weeks and count how often it would have fired.
- **It has been seen to fire and arrive**, with a link that opens.

## Two severities

- **Page**: users are hurt now and waiting makes it worse. It interrupts a person.
- **Ticket**: it needs work this week. It goes into the normal queue.

More levels weaken attention, because people learn to ignore the middle ones.

## Set the limit from an objective

An objective of 99.9 percent over 30 days leaves an error budget of 0.1 percent. The burn rate says how fast it is being used: at 1 it lasts exactly 30 days, and at 14.4 one hour uses 2 percent of it.

A common start for 99.9 percent is a page at 14.4 over one hour, which is 1.44 percent of requests failing, and a ticket at 1 over three days. Also require a short recent window, such as five minutes for the page, so that the alert stops soon after the fault does.

A small project can skip this. "More than 5 percent failed for 10 minutes, and at least 20 requests" is a fair start if past data supports it.

## Low traffic

With four requests an hour, one failure is 25 percent. Require a minimum count, use a longer window, or send artificial requests at a steady rate. For very rare work, make a ticket for each failure and skip percentages.

## Silence

A job that never ran reports no error. Alert on the age of the last success, and on missing data:

```yaml
# A nightly job. 26 hours allows for a late start and a slow run.
- alert: TranscriptArchiveStale
  expr: time() - transcript_archive_last_success_timestamp_seconds > 26 * 3600
  labels: { severity: ticket }
- alert: TranscriptArchiveNotReporting
  expr: absent(transcript_archive_last_success_timestamp_seconds)
  for: 1h
  labels: { severity: ticket }
```

The first rule returns nothing if the metric is gone, so it needs the second. Ask the same of every rule: what happens when its data stops?

## Test an alert safely

1. Test the rule's logic without touching the live one. For Prometheus, write cases for `promtool test rules`.
2. Test delivery with the alert tool's own test message, or a copy of the rule with a low limit and a clear test label. Tell whoever is on duty first.
3. Open the runbook link from the message that arrived, on a phone if that is where pages go.
4. Remove the copy.

Lower a live limit only if no other way exists and the owner agrees. Write down the old value first, put it back, and read the live rule to confirm it.

## Runbooks

Name the file after the alert and keep it where the project keeps such files. Three lines are enough to begin: what it means, what to look at first, and whom to turn to next. Lengthen it only if that first look settles nothing.

State what is known as known and a likely cause as a guess. A tired reader will act on whatever the first line says.

```markdown
# TranscriptArchiveStale

Means: no nightly archive has succeeded for 26 hours. New transcripts have no second copy. Users see nothing yet. Often the storage credential has expired, but check first.

Look first: search the logs for event `archive_finished` or `archive_failed` since yesterday. A failure line names the step. No line at all means the job never started, so look at the scheduler.

Next: if the cause is not clear in 30 minutes, ask the storage owner named in `docs/owners.md`. Do not delete old archives to free space.
```

Correct the runbook as part of closing the incident that showed its fault. An outdated one sends the next person the wrong way.

## Signs of trouble

- An alert that is confirmed every day with no action. Fix its cause, change it or remove it, with the owner's agreement.
- People are woken for processor load while failed uploads have no alert.
- An alert has no runbook, or its link is dead.
