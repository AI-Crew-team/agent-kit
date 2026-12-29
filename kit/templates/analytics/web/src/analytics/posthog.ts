// posthog-js starts only after consent: init is the first call that stores or sends anything.
// Options: https://posthog.com/docs/libraries/js/config
// Init after consent: https://github.com/posthog/posthog-js/blob/main/packages/browser/skills/posthog-js/SKILL.md
import posthog from "posthog-js";
import { CONSENT_GRANTED, EVENT_CONSENT_GRANTED, getConsent, onConsentChange } from "./consent";

// PostHog Cloud, EU region.
const POSTHOG_API_HOST = "https://eu.i.posthog.com";
const DEFAULT_CLIENT = "web";
const PERSON_PROFILES = "identified_only";
const PAGEVIEW_TRIGGER = "history_change";
// An automated browser (the e2e run) is the only one that reports webdriver; posthog-js would drop its events as a bot's.
const IS_AUTOMATED_BROWSER = typeof navigator !== "undefined" && navigator.webdriver === true;

let started = false;

function start(announce: boolean): void {
  const key = import.meta.env.VITE_POSTHOG_KEY;
  if (!key || started) return;
  started = true;
  posthog.init(key, {
    api_host: POSTHOG_API_HOST,
    opt_out_useragent_filter: IS_AUTOMATED_BROWSER,
    person_profiles: PERSON_PROFILES,
    capture_pageview: PAGEVIEW_TRIGGER,
    capture_exceptions: true,
    // Off until the owner chooses the feature (analytics_features); scaffold removes the line of a chosen one.
    disable_session_recording: true,
    disable_surveys: true,
    advanced_disable_feature_flags: true,
    // loaded runs before the first pageview, so that event carries client too.
    loaded: (ph) => ph.register({ client: import.meta.env.VITE_CLIENT_NAME || DEFAULT_CLIENT }),
  });
  if (announce) posthog.capture(EVENT_CONSENT_GRANTED);
}

export function startAnalytics(): void {
  if (getConsent() === CONSENT_GRANTED) start(false);
  onConsentChange((choice) => {
    if (choice === CONSENT_GRANTED) start(true);
  });
}
