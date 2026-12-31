<script setup lang="ts">
import { ref } from "vue";
import { CONSENT_DENIED, CONSENT_GRANTED, getConsent, setConsent } from "../../analytics/consent";
import type { Consent } from "../../analytics/consent";

const CONSENT_TEXT = Object.freeze({
  region: "Cookies",
  notice: "This app counts visits with cookies. Nothing is collected unless you accept.",
  accept: "Accept",
  decline: "Decline",
});

const answered = ref(getConsent() !== null);

function choose(choice: Consent): void {
  setConsent(choice);
  answered.value = true;
}
</script>

<template>
  <aside v-if="!answered" class="consent-banner" role="region" :aria-label="CONSENT_TEXT.region">
    <p>{{ CONSENT_TEXT.notice }}</p>
    <button type="button" @click="choose(CONSENT_GRANTED)">{{ CONSENT_TEXT.accept }}</button>
    <button type="button" @click="choose(CONSENT_DENIED)">{{ CONSENT_TEXT.decline }}</button>
  </aside>
</template>

<style scoped>
.consent-banner {
  position: fixed;
  inset: auto 1rem 1rem;
  display: flex;
  flex-wrap: wrap;
  gap: 0.75rem;
  align-items: center;
  padding: 1rem;
  background: Canvas;
  color: CanvasText;
  border: 1px solid GrayText;
  border-radius: 0.5rem;
}
</style>
