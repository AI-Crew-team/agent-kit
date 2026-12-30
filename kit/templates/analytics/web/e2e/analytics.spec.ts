import { loadEnv } from "vite";
import { expect, test } from "@playwright/test";
import type { Page } from "@playwright/test";

// The PostHog host is intercepted: nothing reaches the real service.
const POSTHOG_HOST = "eu.i.posthog.com";
const POSTHOG_ASSETS_HOST = "eu-assets.i.posthog.com";
const POSTHOG_URLS = "**://*.posthog.com/**";
const CONSENT_STORAGE_KEY = "analytics_consent";
const SETTLE_MS = 1500;
const EVENT_WAIT_MS = 30_000;
const CONSENT_GRANTED = "granted";
const ENV_MODE = "development";
const ENV_PREFIX = "VITE_";
const NO_KEY_REASON = "analytics is off: no PostHog key in .env";
const HOME_PATH = "/";
const BUTTON_ROLE = "button";
// The button texts of ConsentBanner.vue.
const ACCEPT = { name: "Accept" };
const DECLINE = { name: "Decline" };
const EMPTY_REPLY = {
  status: 200,
  contentType: "application/json",
  headers: { "access-control-allow-origin": "*" },
  body: "{}",
};
const { VITE_POSTHOG_KEY: key } = loadEnv(ENV_MODE, process.cwd(), ENV_PREFIX);

test.skip(!key, NO_KEY_REASON);

async function watchPostHog(page: Page): Promise<string[]> {
  const seen: string[] = [];
  await page.route(POSTHOG_URLS, async (route) => {
    seen.push(new URL(route.request().url()).host);
    await route.fulfill(EMPTY_REPLY);
  });
  return seen;
}

test("sends nothing before consent, then sends after Accept", async ({ page }) => {
  const seen = await watchPostHog(page);
  await page.goto(HOME_PATH);
  await expect(page.getByRole(BUTTON_ROLE, ACCEPT)).toBeVisible();
  await page.waitForTimeout(SETTLE_MS);
  expect(seen).toEqual([]);

  await page.getByRole(BUTTON_ROLE, ACCEPT).click();
  // The assets host only serves PostHog's script (the route above allows it); an event goes to the event host, and PostHog batches events.
  await expect.poll(() => seen.includes(POSTHOG_HOST), { timeout: EVENT_WAIT_MS }).toBe(true);
  expect(await page.evaluate((k) => localStorage.getItem(k), CONSENT_STORAGE_KEY)).toBe(CONSENT_GRANTED);
});

test("sends nothing after Decline, and the choice is kept", async ({ page }) => {
  const seen = await watchPostHog(page);
  await page.goto(HOME_PATH);
  await page.getByRole(BUTTON_ROLE, DECLINE).click();
  await page.waitForTimeout(SETTLE_MS);
  expect(seen).toEqual([]);

  await page.reload();
  await expect(page.getByRole(BUTTON_ROLE, ACCEPT)).toHaveCount(0);
  await page.waitForTimeout(SETTLE_MS);
  expect(seen).toEqual([]);
});
