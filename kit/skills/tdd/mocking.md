# Stand-ins for outside dependencies

Every stand-in is a guess about how the real thing behaves. Use one only where the real thing is slow, unpredictable or out of your control.

| Dependency | In tests |
|---|---|
| Your own modules and helpers, anything in the process | The real one |
| Database, file system | A real test database or a temporary folder. Use a stand-in only if neither can run |
| Clock, random values | A fixed time, a fixed seed |
| Your own service over the network | An interface in front of it, with a simple in-memory version (`kit-docs/codebase-design/DEEPENING.md` in the agent config folder) |
| Another company's service | A stand-in behind an interface you own |

## Pick the simplest kind

- A **stub** returns fixed data. Use it when the code only reads.
- A **fake** works in a simple way, such as a store kept in a map. Use it when the code writes and then reads.
- A **mock** checks the calls it receives. Use it last, because it ties the test to how the code makes its calls.

When the visible effect is an outgoing message, such as an email, the message is the result. Let a fake outbox record it, then assert its recipient and content.

## Pass dependencies in

```ts
// Hard to test: builds its own client, so every test needs the network
async function shouldWater(place: string) {
  const forecast = new ForecastClient(process.env.FORECAST_KEY);
  return (await forecast.rainMm(place)) < DRY_LIMIT_MM;
}

// Better: the caller supplies the forecast
interface Forecast { rainMm(place: string): Promise<number> }

async function shouldWater(place: string, forecast: Forecast) {
  return (await forecast.rainMm(place)) < DRY_LIMIT_MM;
}

test("waters the garden when no rain is expected", async () => {
  const dry: Forecast = { rainMm: async () => 0 };
  expect(await shouldWater(GARDEN, dry)).toBe(true);
});
```

## Name each outside operation

```ts
// Hard to fake: one function, many return shapes, so the fake must branch on the path
interface Transit { request(path: string): Promise<unknown> }

// Better: one return type each
interface Transit {
  departures(stop: string): Promise<Departure[]>;
  alerts(line: string): Promise<Alert[]>;
}
```

A test for the departure board now supplies `departures` alone, if the board asks for only `Pick<Transit, "departures">`.

## Keep the stand-in honest

A fake keeps passing after the real service changes. Write a small set of checks and run it against both the fake and the real adapter. If you cannot call the service from tests, record real responses, build the stand-in from them and refresh them on a set date. Include one failure, such as a timeout, because a stand-in that always succeeds leaves the error path untested.
