# Metrics

A metric gives totals and speeds over all traffic. It cannot say which item failed, so pair it with a log.

## What to measure

| You have | Measure |
|---|---|
| Something that serves requests, or an outside service it depends on (RED) | Rate, errors, duration |
| Something with limited capacity, such as a queue, connection pool or host (USE) | How full it is, how much is waiting, errors |
| A queue consumer | Items waiting, age of the oldest item, time per item |
| A scheduled job | Time of the last success, duration, items processed |

Age of the oldest item often says more than queue length. Ten thousand items may clear in a minute, while three may have been stuck since morning.

Measure an outside service from your side of the call, timeouts included. Its own status page does not know what your users got.

## Choose the instrument

- **Counter**: only grows, such as failures. Query its rate.
- **Gauge**: a present value that can fall, such as items waiting.
- **Histogram**: a spread of values, such as durations. It also counts them.

Read the 50th, 95th and 99th percentile of a duration. A mean hides the slowest requests: 98 calls at 0.1 s and two at 10 s average 0.3 s, a speed no caller saw.

One histogram with an `outcome` label can give rate, errors and duration together. Add a separate counter only if this is too costly or the project already does it that way.

```ts
import { metrics } from "@opentelemetry/api";

const MS_PER_SECOND = 1000;
const TARGET_SECONDS = 30; // The promise we made to users.
const BOUNDARIES = [1, 5, 10, 20, TARGET_SECONDS, 60, 120];

const duration = metrics.getMeter("transcripts").createHistogram("transcription.duration", {
  unit: "s",
  advice: { explicitBucketBoundaries: BOUNDARIES },
});

type Provider = "north" | "south"; // Closed set: adding one is a code change.

export async function measured<T>(provider: Provider, call: () => Promise<T>): Promise<T> {
  const startedAt = performance.now();
  let outcome = "failed";
  try {
    const result = await call();
    outcome = "succeeded";
    return result;
  } finally {
    duration.record((performance.now() - startedAt) / MS_PER_SECOND, { provider, outcome });
  }
}
```

The bucket `advice` option is marked experimental in the JavaScript API, so check it for the installed version. OpenTelemetry's default boundaries run from 5 to 10,000 and suit milliseconds. If you record seconds and forget to set boundaries, nearly everything lands in the first bucket.

## Histogram boundaries and percentiles

Put one boundary exactly at the target latency. Then the share of requests within the target is a count, not an estimate. Put a few more on each side of it.

Percentiles from several instances cannot be averaged. Add up the buckets first, then compute. In Prometheus:

```promql
histogram_quantile(0.95, sum by (le) (rate(transcription_duration_seconds_bucket[5m])))
```

This is for classic histograms. Prometheus recommends its newer native histograms where the whole setup supports them.

## Labels

Each distinct set of label values is a separate time series. Multiply before you add one: 4 providers, 2 outcomes and 10 series per classic histogram make 80 for each instance. Add a label with 50,000 accounts and it is 4 million.

| Good label | Bad label | Use this instead |
|---|---|---|
| Route pattern `/recordings/:id` | Full address | The pattern in the label, the item in a log |
| Status group `5xx` | Error text | A short list of error codes |
| Provider name | Person, account or request identifier | A log field or span attribute |

Text from a client is unlimited even if it looks like a short list. A caller can send any word as the HTTP method. Map known methods to themselves and all others to one value. OpenTelemetry uses `_OTHER` for this. Treat unmatched routes in the same way.

## Names

Follow the project's pattern. Without one, use the base unit and put it in the name, such as `_seconds` or `_bytes`. In Prometheus, a counter ends in `_total`. OpenTelemetry takes the unit as a separate option, and an exporter may change the name, so look up the final name in the backend before you write a query.

When a name or label changes, search dashboards, alert rules and recording rules, and update them in the same piece of work. A query for a name that is gone shows an empty panel, and its alert stays quiet.

## Library choice

OpenTelemetry's metrics API ties you to no vendor and shares its setup with tracing. A Prometheus client is the common alternative. The advice here is the same for both.

- Node: npm marks `prom-client` as deprecated and names `@prometheus-io/client` as its replacement. Keep a present `prom-client` and propose the move separately.
- Go: `promauto` constructors register the metric when they create it, and panic if that fails, for example on a duplicate name. Create metrics once at start, never per request. In tests, use `promauto.With` and a new registry.

## Processes that end

A job can finish before anything collects its metrics. Flush or push before exit, on the failure path as well. For Prometheus, the Pushgateway is meant for the outcome of batch jobs tied to a service, not for general use.

Always record the time of the last success as a gauge. It is the only signal that shows a job that never ran.

## From a metric to one example

A spike says that something is wrong but not for whom. The trace identifier in logs gives a path from the time and route to a trace, then to its lines. Exemplars attach a trace identifier to a histogram sample, if both client and backend support them. Prometheus stores them only with a feature flag.
