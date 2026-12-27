# Analytics with PostHog

Scaffold wires PostHog only when the person answers yes to "Will anyone besides you use this app?". The answers fields are `analytics` (`on` or `off`) and `posthog_key`. Only a web project gets code today. Another platform with analytics on gets the hand-over line `no PostHog code for <platform> yet`. The person makes the PostHog project in PostHog Cloud EU and gives the key. The code is in `kit/templates/analytics/web/`. Option names were checked against https://posthog.com/docs/libraries/js/config.

## Features

After a yes to analytics, ask which extra PostHog features the person wants: replay (session recordings), flags (feature flags), surveys, experiments (A/B tests; they need flags, so choosing them keeps flags on). The answers field is `analytics_features`, a list of those words, and it is allowed only with analytics on. A feature that is not in the list is switched off in `src/analytics/posthog.ts` (`disable_session_recording`, `disable_surveys`, `advanced_disable_feature_flags`), so nothing is recorded or loaded that nobody chose. On the non-technical track, do not ask: the features are off by default, an empty list, and the hand-over says how to turn one on. The technical track gets the four words with one plain line each. Error capture (`capture_exceptions: true`) is always on, because PostHog error tracking replaces a separate error service.

## Consent

- A cookie banner (`ConsentBanner.vue`, in the UI-kit folder) shows on the first visit. PostHog starts only after consent: the banner comes before the first call to `posthog.init`, so nothing is stored or sent until the person presses Accept.
- The choice is stored in localStorage under `analytics_consent`, as `granted` or `denied`, so the banner asks once.
- Decline means no PostHog code runs at all. The event `consent_denied` is in the contract but never sent.
- Native apps show the same choice on first launch, with the same storage idea and the same two buttons.
- `e2e/analytics.spec.ts` proves it: the PostHog host is intercepted, nothing is sent before Accept, something is sent after it, and nothing after Decline.

## Events

- Names are `object_action` in lowercase with underscores, such as `consent_granted`. They live in `contracts/events.json`, and every client of a product uses the same names.
- Every event carries a `client` property (`web`, `mac`, `ios` and so on), registered once at start from `VITE_CLIENT_NAME`.
- The first two events are `consent_granted` and `consent_denied`. A new event is added to the file in the same change that sends it.
- PostHog error tracking replaces a separate error service. Logs, metrics and traces stay with the `observability` skill.
- No session replay for native desktop apps.

## Keys

- A product has two PostHog projects, dev and production, each with its own key. The key is a public project key, not a secret, but the kit keeps it out of tracked files: `.env` holds it and git ignores that file. `.env.example` shows the names.
- Production gets its key where the app is built, as `VITE_POSTHOG_KEY`.
- A personal API key, for reading data or managing the project, is a secret. Keep it in the Keychain (a Linux secret store on Linux) and run a command that needs it through the kit's secret helper, never in a file or in the chat.
- With no key at scaffold time, `.env` holds an empty key, nothing is sent, and the hand-over names an item to add the PostHog key.
