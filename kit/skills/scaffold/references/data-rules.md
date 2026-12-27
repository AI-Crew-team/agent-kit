# Data rules

The database, the API style and the sign-in of a new project with a back end. Run `bash <skill folder>/scripts/pick.sh` for the first two and record its result and its reason line in the answers file (`database` and `database_reason`, `api_style` and `api_reason`).

## Database

Postgres, unless a signal holds. Split the product into its parts (messages, orders, users) and name the signals that hold for each part.

Signals for a document store:
- `variable-fields`: records of one kind have different fields that users or outside systems define.
- `high-volume-events`: a high volume of events, logs or documents that are rarely updated and never joined.
- `nested-document`: a record is one deep nested document, read and written whole.

Signals that keep Postgres:
- `money`: amounts, prices, balances.
- `bookings`: reservations and anything with a slot or a date that must not clash.
- `stock`: counted items that go up and down.
- `atomic-multi-record`: two or more records must change together or not at all.
- `cross-kind-reports`: reports that combine several kinds of record.

A part with a keep signal is relational, even when a document signal holds too. The result:
- MongoDB when most of the data matches a document signal and no part needs Postgres.
- Both when a relational core sits next to one part that matches a document signal.
- Postgres in every other case, including a part with no signal at all.

Add-on stores, only on a named need: Redis for a cache or a queue, object storage for files, pgvector for embeddings. Do not add one on a guess.

The technical track sees the result and the reason and says yes or changes it. The non-technical track is told in plain words which database was chosen and why, and is not asked. The rule does not wait for a digest: it is written here and the skill applies it now. Record each choice as `database_reason` and `api_reason`: the script writes them as the ADRs `docs/adr/0002-database.md` and `docs/adr/0003-api-style.md`.

## API style

REST with an OpenAPI file when the product has one UI client. GraphQL through gqlgen when it has two or more. A product with no UI client (a server only) gets REST. Run `scripts/pick.sh api N` with N the number of UI clients.

How the skill gets N: on the technical track, ask how many UI clients there will be (web, Mac, iOS, Android, Windows each count as one). On the non-technical track, do not ask: count the devices from the devices answer (a web app plus a phone app is two) and say the result in plain words.

## Sign-in

Only when the product has sign-in. Email with password (hashed with argon2id), passkeys and Google sign-in, built in the Go server and in each client. Other methods only on request.

The Google client id and secret are per project: they come from the person's own Google project, and nothing of the kit or of another project is reused. The skill asks for them. With none, it sets `google_client` to `missing`, leaves Google sign-in off, and files a tracker item to add it later; the hand-over says `google sign-in is off: no client id`. Never write the secret into a file the skill creates; say where the person puts it.

Answers fields: `signin` is `none` or a comma list of `email`, `passkey` and `google`; `google_client` is `set` or `missing` and only exists when `signin` includes `google`.
