# Bug report intake

A Cloudflare Worker that takes `/report-bug` reports, mails each one to the reports mailbox with its
attachments, and posts a short notice to Discord. It is not deployed. Until it is, the client has no
endpoint and writes a mail file for the reporter to send by hand.

It runs on Cloudflare, and installing the kit does not set it up.

## What it does

- `POST /v1/reports` takes one report as JSON. The recipient is fixed in the settings and never read
  from the request.
- A mail written to the address by hand is forwarded to the mailbox and announced as
  `Report by email`, with no subject or sender.
- A cron run every 5 minutes retries Discord notices and reports stuck sends.
- The database holds the ID, the digest, the five notice fields, the states and a salted hash of the
  sender's IP address. It holds no mail body and no attachment.

| Answer | Meaning |
|---|---|
| 202 `accepted` | The mail service took the mail. |
| 202 `pending` | Another request is sending this report. Retry later with the same ID. |
| 200 `accepted`, `duplicate` | Sent before. No second mail. |
| 400, 404, 405, 415 | The request is wrong. |
| 409 | The ID was used for another payload. |
| 413 | Over 12 MB. |
| 429 | Over 5 new reports an hour from one address, or 100 a day in all. See `Retry-After`. |
| 500, 502 | Not sent. A retry with the same ID is safe. |

Attachments are limited to 5 files and 8 MiB in all.

## Deploy

You need [wrangler](https://developers.cloudflare.com/workers/wrangler/install-and-update/). Run its commands in this folder. Test first with a test mailbox as `REPORTS_TO` and `ALERT_TO` and a test channel's webhook. Switch to
the real ones after one report and one handwritten mail arrived as expected.

1. Turn on Email Routing for the domain. Add the mailbox and the alert address as destination
   addresses and confirm the verification mails. The Worker cannot send to an unverified address.
2. `cp wrangler.toml.example wrangler.toml` and fill the placeholders. `REPORTS_FROM` is an address on
   the routed domain. `REPORTS_TO` must not be the public reports address, or mail would loop.
3. `wrangler d1 create <database-name>`, put the ID in `wrangler.toml`, then
   `wrangler d1 execute <database-name> --remote --file=schema.sql`.
4. `wrangler secret put DISCORD_WEBHOOK_URL` and `wrangler secret put IP_HASH_SALT`. The salt is any
   long random text. Without it every report is refused.
5. `wrangler deploy`.
6. In Email Routing, route the public reports address to this Worker.
7. Send a test report to the Worker's URL, then a handwritten mail. Then set the client's `endpoint`,
   in [kit/report.json](../../kit/report.json), to `https://<worker-host>/v1/reports`.

The webhook URL is a secret. The service never logs it, and logs no request content.

## When something stops half way

| Where it stops | What happens |
|---|---|
| Before the mail is sent | The row stays `received` or `sending`. A retry sends it, after the 15 minute lease if it was claimed. |
| The mail service refuses the mail | The row is `failed`, the answer is 502, a retry sends. |
| Mail sent, database write fails | Written again up to 3 times. The answer is still `accepted`. If all fail there is no Discord notice, and after an hour one alert mail asks to check the mailbox. A retry of the same ID after 15 minutes would mail it again. |
| Mail sent, Worker dies before the write | The client sees no answer. A retry within 15 minutes gets `pending`. A later retry mails the report a second time, with the same Message-ID. Without a retry, the alert mail comes after an hour. |
| A send takes longer than the 15 minute lease and a retry arrives | Two mails with the same Message-ID. |
| Notice posted, database write fails | Written again up to 3 times. If all fail, or the Worker dies first, the notice is posted a second time after its 2 minute lease, with the same report ID. |
| Discord is down | The client's answer does not change. Retries wait 5 minutes, doubling up to 6 hours, or longer if Discord asks. After 6 failures one alert mail goes out and the retries become daily. |
| Alert mail fails | It is tried again: at the next cron run for a stuck send, at the next retry for a notice. |
| Handwritten mail forwarded, database write fails | The sending server is told to try again, so the mailbox can get the mail twice. |

A mail service that accepts a mail has not delivered it yet. A later bounce is not seen here.

## Limits to know

- Anyone who finds the endpoint can send. The rate limits bound this, and someone can use up the daily
  100 to block others. Those then get 429 and can send the mail by hand.
- At most 100 handwritten mails a day get a notice. All are forwarded.
- Rows are never deleted.
- A large report needs more CPU time than the Workers Free plan gives. Plan for the paid plan.

## Not yet proven on Cloudflare

Nothing here has run on Cloudflare. Check these at the first deploy:

- Sending a raw `EmailMessage` to a verified destination on a domain that has Email Routing only.
- The lazy `import("cloudflare:email")` surviving the bundling by `wrangler`.
- The CPU time and memory needed for a report near 12 MB.
- Discord's `Retry-After` header on a webhook 429.

## Tests

`npm test` here runs them with node 24. There are no dependencies.
