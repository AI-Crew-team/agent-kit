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
const { VITE_POSTHOG_KEY: key } = loadEnv("development", process.cwd(), "VITE_");

test.skip(!key, "analytics is off: no PostHog key in .env");

async function watchPostHog(page: Page): Promise<string[]> {
  const seen: string[] = [];
  await page.route(POSTHOG_URLS, async (route) => {
    seen.push(new URL(route.request().url()).host);
    await route.fulfill({
      status: 200,
      contentType: "application/json",
      headers: { "access-control-allow-origin": "*" },
      body: "{}",
    });
  });
  return seen;
}

test("sends nothing before consent, then sends after Accept", async ({ page }) => {
  const seen = await watchPostHog(page);
  await page.goto("/");
  await expect(page.getByRole("button", { name: "Accept" })).toBeVisible();
  await page.waitForTimeout(SETTLE_MS);
  expect(seen).toEqual([]);

  await page.getByRole("button", { name: "Accept" }).click();
  // The assets host only serves PostHog's script (the route above allows it); an event goes to the event host, and PostHog batches events.
  await expect.poll(() => seen.includes(POSTHOG_HOST), { timeout: EVENT_WAIT_MS }).toBe(true);
  expect(await page.evaluate((k) => localStorage.getItem(k), CONSENT_STORAGE_KEY)).toBe("granted");
});

test("sends nothing after Decline, and the choice is kept", async ({ page }) => {
  const seen = await watchPostHog(page);
  await page.goto("/");
  await page.getByRole("button", { name: "Decline" }).click();
  await page.waitForTimeout(SETTLE_MS);
  expect(seen).toEqual([]);

  await page.reload();
  await expect(page.getByRole("button", { name: "Accept" })).toHaveCount(0);
  await page.waitForTimeout(SETTLE_MS);
  expect(seen).toEqual([]);
});
