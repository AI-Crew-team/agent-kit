# Module design

Read this when a change adds a module, moves a duty between modules or alters an interface. A small change inside an existing interface needs none of it. An existing project convention wins unless the owner agrees to change it. [Words](#words) defines the terms.

## Settling a shape

Do this yourself, without subagents. Write signatures only, about 15 lines, which `planning` records as a numbered decision.

1. **Survey.** Open every module involved, beyond the file already open. Record which state each holds now, who else writes it and who calls it.
2. **Draft two options.** They must differ in who owns some state or where a seam sits. New names alone do not count. For each, list entry points, guarantees, failures, hidden detail and adapters.
3. **Choose one.** Each piece of state gets one owner and each job one route, because second writers and parallel routes drift apart. Justify it by state ownership, depth and locality. Give the other one line on why it lost.

Use [DESIGN-IT-TWICE.md](DESIGN-IT-TWICE.md) only when this leaves a costly decision open, or the owner asks for alternatives.

## Judging a module

Run the **deletion test**: imagine the module gone. If its callers lose nothing, it is a pass-through, so remove it. If each caller would have to write the same logic again, keep it.

Aim for much behaviour behind a small interface. Signs of a poor one:

- Callers must follow an order that nothing states or enforces.
- Several callers repeat the same steps around a call.
- A flag selects between unrelated behaviours.
- Inner types or storage details appear in results.
- One change of rule edits many files.

To fix one, cut entry points, simplify inputs, or move a decision inside. When you need a second workaround for one awkwardness, change the interface.

Before, every caller combines three thin functions:

```ts
loadToken(accountId): Token
isExpired(token, now): boolean
refreshToken(token): Token   // the caller must also save it
```

After, one entry point does the whole job:

```ts
accessTokenFor(accountId): Promise<Token>
// guarantees: the token is valid now; parallel calls share one refresh
// fails with: AccountDisconnected
```

Expiry, saving and the refresh race have one owner.

## Placing seams

- Put a replaceable seam only where at least two adapters will fill it. A real one and a test one count: that is a real seam. With one it is a hypothetical seam, only an extra hop.
- A module may have seams between its own parts, and its own tests may use them. Never expose them, even to ease a test.
- Keep two modules apart when they change for unrelated reasons, have different owners or release times, or share only a name. Prefer two deep modules to one with unrelated duties.

## Failures

Failures are part of the interface. Remove those the module can settle itself: deleting a file that is already gone can succeed. Name the rest, above all any that changes what the caller does next.

## Making it testable

Test through the interface, as callers do. If a test needs to look behind it, suspect the shape.

Pass outside dependencies in, and return a value where you can. Fewer entry points and inputs mean fewer test cases and less setup.

```ts
// Hard to test: reads the clock itself and edits the caller's array
dropStale(readings: Reading[]): void

// Easy to test: the time comes in, a new array comes out
freshReadings(readings: Reading[], now: Date): Reading[]
```

## Words

Keep to these words in design talk.

- **Module:** code with an outside and an inside, at any size: one function, or a slice through several tiers. Not "component", "service" or "unit".
- **Interface:** all that a caller has to know: types, rules that always hold, call order, failures, configuration, speed. Not "API" or "signature".
- **Implementation:** the code inside a module.
- **Depth:** how much useful behaviour a caller gets for what it must learn, not a ratio of line counts. A **deep** module gives much for little. Learning a **shallow** one costs about as much as reading its code.
- **Seam:** a point where you can swap behaviour without editing the code there. Here, also the place where a module meets its callers. Choose it separately from what goes inside. Not "boundary", which domain-driven design uses for bounded contexts.
- **Port:** the interface a module defines for something it needs from outside.
- **Adapter:** code that fills a port, whatever its size.
- **Locality:** the knowledge, changes, faults and checks for one matter sit in one place. The maintainer gains this from depth.
- **Leverage:** one thing learned or written serves many calls and tests. The caller gains this from depth.

Elsewhere the avoided words are fine. "System boundary", the edge of the program, always stays valid.
