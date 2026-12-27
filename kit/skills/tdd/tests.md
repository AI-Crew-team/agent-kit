# Test examples

The examples use TypeScript and Vitest. Imports of the code under test are left out.

## Check the result, not the internal call

```ts
const CAFE_NOTE = { title: "Café list" };
const PLAIN_QUERY = "cafe";

// Bad: fails when the helper is renamed or inlined, passes when search is broken
vi.mock("./normalise", () => ({ normalise: vi.fn((text: string) => text) }));

test("calls normalise", () => {
  searchNotes([CAFE_NOTE], PLAIN_QUERY);
  expect(normalise).toHaveBeenCalled();
});

// Better: any correct search passes
test("finds a note when the query leaves out accents", () => {
  expect(searchNotes([CAFE_NOTE], PLAIN_QUERY)).toEqual([CAFE_NOTE]);
});
```

## Read back through the interface

```ts
const CHANNEL = "releases";

// Bad: fails when a column is renamed, though muting still works
test("sets the muted column", async () => {
  await settings.mute(CHANNEL);
  const row = await db.get("SELECT muted FROM channel WHERE name = ?", CHANNEL);
  expect(row.muted).toBe(1);
});

// Better: asks the question a caller asks
test("keeps a channel muted after it is muted", async () => {
  await settings.mute(CHANNEL);
  expect(await settings.isMuted(CHANNEL)).toBe(true);
});
```

Look at stored data directly when that data is the promise: an export file, or a table that another system reads. Then its format is the interface.

## Write down the expected value

The specification says 200 words a minute, rounded up to a whole minute.

```ts
const WORDS = 401;

// Bad: repeats the code, so a wrong rounding rule passes on both sides
test("calculates reading time", () => {
  expect(readingMinutes(WORDS)).toBe(Math.ceil(WORDS / WORDS_PER_MINUTE));
});

// Better: worked by hand from the specification
const MINUTES_FOR_401_WORDS = 3;

test("rounds reading time up to a whole minute", () => {
  expect(readingMinutes(WORDS)).toBe(MINUTES_FOR_401_WORDS);
});
```

The input matters too. With 400 words, rounding up and rounding down both give 2, so the test would miss the fault. Choose an input for which the likely mistake gives a different answer.

## Warning signs

- The test replaces a module from your own code.
- It calls a private function, or one exported only for tests.
- It asserts how often or in what order internal functions run.
- Its name tells the mechanism ("calls", "sets the flag") and not the result.
- Its name needs "and". Check one idea per test. Several assertions are fine when they describe one result.
- You cannot name a fault in the code that would make it fail.
