// The visitor's cookie choice. localStorage keeps it, so the banner asks once and PostHog starts only after "granted".
export const CONSENT_STORAGE_KEY = "analytics_consent";
export const CONSENT_GRANTED = "granted";
export const CONSENT_DENIED = "denied";
// Names from contracts/events.json. consent_denied is never sent: a visitor who declined is not tracked, not even for that.
export const EVENT_CONSENT_GRANTED = "consent_granted";
export const EVENT_CONSENT_DENIED = "consent_denied";

export type Consent = typeof CONSENT_GRANTED | typeof CONSENT_DENIED;
type Listener = (choice: Consent) => void;

const listeners = new Set<Listener>();

export function getConsent(): Consent | null {
  try {
    const stored = localStorage.getItem(CONSENT_STORAGE_KEY);
    return stored === CONSENT_GRANTED || stored === CONSENT_DENIED ? stored : null;
  } catch {
    // Storage can be blocked. No stored choice means the banner shows and nothing is sent.
    return null;
  }
}

export function setConsent(choice: Consent): void {
  try {
    localStorage.setItem(CONSENT_STORAGE_KEY, choice);
  } catch {
    // The choice then lasts only until the page closes.
  }
  listeners.forEach((listener) => listener(choice));
}

export function onConsentChange(listener: Listener): void {
  listeners.add(listener);
}
