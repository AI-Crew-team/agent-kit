<script setup lang="ts">
import { ref, computed } from "vue";
const props = defineProps<{ title: string; items: string[] }>();
const count = ref(0);
const label = computed(() => props.title + ": " + count.value);
function add() {
  count.value += 1;
}
</script>

<template>
  <div class="card" :class="{ active: count > 0 }">
    <h1>{{ label }}</h1>
    <ul>
      <li v-for="item in props.items" :key="item">{{ item }}</li>
    </ul>
    <button type="button" @click="add">Add</button>
  </div>
</template>

<style scoped>
.card {
  padding: 8px;
  margin: 0 auto;
}
.card.active {
  color: red;
}
</style>
