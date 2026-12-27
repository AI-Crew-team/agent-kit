# Type system discipline

Ask of any new type: **which wrong value can I still write, and would it do harm?** Change the type until the harmful ones do not compile.

- **State.** Give each state its own variant with only the data that state has. Loose flags allow contradictions.
- **New variants.** Add an exhaustiveness check, so that a variant nobody handles fails the build.
- **Same representation, different meaning.** Give two sorts of id, or two units, distinct types (branded types in TypeScript). Create each in one checked function.
- **Outside data.** It has no trusted type until a parser returns one. A cast is not a parser. `boundary-discipline.md` says where to parse.
- **Existing schema.** Generate or infer the type from it. A second handwritten copy will drift.

```ts
// Wrong: { sending: true, sentAt: now, error: "timeout" } compiles
type Message = { sending: boolean; sentAt?: Date; error?: string };

// Right: a sent message has no error, and a failed one always does
type Message =
  | { state: "sending" }
  | { state: "sent"; sentAt: Date }
  | { state: "failed"; error: string };

function label(message: Message): string {
  switch (message.state) {
    case "sending": return "Sending";
    case "sent": return "Sent";
    case "failed": return message.error;
    default: {
      const unhandled: never = message; // a fourth state fails here
      return unhandled;
    }
  }
}
```

## Limit

A distinct type for every string is noise. Add one where a mix-up is plausible and harmful: Passing a customer id where an account id belongs moves money wrongly. Nobody mixes up a page title. If a rule needs type code that the next reader cannot follow, check it in the constructor instead.
