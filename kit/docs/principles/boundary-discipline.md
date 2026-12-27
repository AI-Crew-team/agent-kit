# Boundary discipline

Ask of any check: **did this value just come from outside, or has something already guaranteed it?**

- **Just came from outside.** Check it here and convert it to the program's own type. Outside means command arguments, config, files, network responses, queue messages, database rows, user input and results of third-party calls.
- **Already guaranteed** by a parser, constructor or type. The check is redundant. Remove it.
- **Came from outside earlier, and nobody checked it.** Move the check to the entry point. Do not just delete it.

```ts
// Wrong: raw config travels inward, so every user of it checks again
function nextDelay(env: Env, attempt: number) {
  const base = Number(env.RETRY_MS);
  return (Number.isNaN(base) ? DEFAULT_RETRY_MS : base) * attempt;
}

// Right: loadConfig(env) ran at startup and rejected a bad RETRY_MS by name
function nextDelay(config: Config, attempt: number) {
  return config.retryMs * attempt;
}
```

Translate failures of outside systems at the same place: the core sees `PaymentDeclined`, not an HTTP status. Keep framework and wire format types out of the core's public interface.

Ask of logic in a handler, command or component: **can I test this decision with plain values, without starting the framework?** If not, move it into a function that takes values and returns a value, and leave input and output outside.

## When an inner check stays

- It guards against a security hole or data loss, such as checking the owner right before a delete.
- It asks about state that can change after entry, such as stock left. That is a decision, not validation, and belongs in the core.
