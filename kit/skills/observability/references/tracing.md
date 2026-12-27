# Tracing

Add tracing when a question asks where time went across services, or across steps that run later. For one process with one slow call, a duration in the log is enough. For two services, automatic instrumentation already costs little code.

The packages are new dependencies, so the owner agrees first.

## Maturity of OpenTelemetry

OpenTelemetry is the open standard. Status from opentelemetry.io/docs/languages, checked in December 2026:

| Language | Traces | Metrics | Logs |
|---|---|---|---|
| JavaScript | Stable | Stable | Development |
| Go | Stable | Stable | Stable |
| Python | Stable | Stable | Development |

Look it up again before you decide. Where logs are immature, keep the project's logger and add the trace identifier to its lines. Stable logs are no reason to replace a logger that works.

## Set up

Automatic instrumentation covers HTTP, gRPC and the usual database clients. It patches libraries, so it must start before they are loaded. If it starts late, there is no error, only missing spans.

### Node

Packages: `@opentelemetry/sdk-node`, `@opentelemetry/api`, `@opentelemetry/auto-instrumentations-node`.

```js
// telemetry.mjs
import { NodeSDK } from "@opentelemetry/sdk-node";
import { getNodeAutoInstrumentations } from "@opentelemetry/auto-instrumentations-node";

const sdk = new NodeSDK({
  serviceName: "transcripts",
  instrumentations: [getNodeAutoInstrumentations()],
});
sdk.start();

export const stopTelemetry = () => sdk.shutdown();
```

The load command depends on what Node runs, not on the syntax in the TypeScript source:

```sh
# CommonJS output. Write the file above with require() and module.exports.
node --require ./telemetry.cjs app.js

# ES modules. Without the loader hook, imported libraries are not patched.
node --experimental-loader=@opentelemetry/instrumentation/hook.mjs --import ./telemetry.mjs app.js
```

A CommonJS program also needs the hook if a dependency is an ES module that imports the library you want traced. The hook's flag is due to change, so read `doc/esm-support.md` in the opentelemetry-js repository.

Call `stopTelemetry()` as the last step of the program's own shutdown, after the server has finished its open requests. A separate signal handler that exits when the flush is done can cut those requests off. The package also has a newer `startNodeSdk()`, still under active development in December 2026.

Set the destination with `OTEL_EXPORTER_OTLP_ENDPOINT`. For a local test, `OTEL_TRACES_EXPORTER=console` prints spans.

### Go

Packages: `go.opentelemetry.io/otel`, `go.opentelemetry.io/otel/sdk`, an exporter, and an instrumentation for each library, such as `go.opentelemetry.io/contrib/instrumentation/net/http/otelhttp`.

At start, register each part yourself:

```go
otel.SetTracerProvider(tracerProvider)
otel.SetMeterProvider(meterProvider) // Only if you use its metrics.
otel.SetTextMapPropagator(propagation.TraceContext{})
```

Without the last line nothing is sent or read in headers, so each service makes its own trace. Wrap the server with `otelhttp.NewHandler`, pass `ctx` through every call, and call `Shutdown` on the providers before exit.

### Python

No code change is needed. Install with the project's package manager:

```sh
pip install opentelemetry-distro opentelemetry-exporter-otlp
opentelemetry-bootstrap -a install   # Adds instrumentation for installed libraries.
opentelemetry-instrument python app.py
```

The second command installs packages too. List them for the owner and pin them where the project pins the rest.

## Spans you write

Write a span by hand only for a unit of work with a business meaning, such as "transcribe recording". A span for each helper function hides the shape of the trace.

Give it attributes a person would search on: the provider, the recording's identifier, the number of audio minutes. Keep private data out. Attributes from automatic instrumentation need a look too, above all addresses and `db.query.text`. Exception messages also end up on spans.

## Carry the context across a queue

HTTP instrumentation passes the W3C `traceparent` header for you. For a queue, check that an instrumentation exists for your client. If not, write the context into the message metadata and read it back. A consumer that skips this starts an unrelated trace.

```ts
import { context, propagation, SpanKind, SpanStatusCode, trace } from "@opentelemetry/api";

// Sender
const headers: Record<string, string> = {};
propagation.inject(context.active(), headers);
await queue.send({ headers, recordingId });

// Consumer
const parent = propagation.extract(context.active(), message.headers);
const options = { kind: SpanKind.CONSUMER, attributes: { "recording.id": message.recordingId } };
await trace.getTracer("transcripts").startActiveSpan("transcribe recording", options, parent, async (span) => {
  try {
    await transcribe(message.recordingId);
  } catch (error) {
    span.recordException(error as Error);
    span.setStatus({ code: SpanStatusCode.ERROR });
    throw error;
  } finally {
    span.end();
  }
});
```

## Put the trace identifier in logs

- Node: the pino, winston and bunyan instrumentations add `trace_id` and `span_id` to lines.
- Python: `OTEL_PYTHON_LOG_CORRELATION=true` adds `otelTraceID` and `otelSpanID` to standard log records and sets a format through `logging.basicConfig()`. That format has no effect if the project has already set up its handlers, so add the fields to its own formatter.
- Go, or any other logger: read the span context from the current context in the logger's handler.

Keep the execution identifier as well. An unsampled trace leaves nothing to look up, and the log lines must still group.

## Sampling

Pick one of two setups. They need opposite settings.

| | Decide at the start | Decide at the end |
|---|---|---|
| How | The SDK keeps a fixed share | The SDK sends everything, and the collector chooses |
| Setting | `OTEL_TRACES_SAMPLER=parentbased_traceidratio` and `OTEL_TRACES_SAMPLER_ARG=0.1` | SDK default, `parentbased_always_on`, and a tail sampling rule in the collector |
| Failures | Lost at the same rate as the rest | All kept, if the rule says so |
| Price | Low | All spans travel to the collector, and all spans of a trace must reach the same collector instance |

Start with the first at a low rate. Move to the second when a question needs every failure. A trace dropped at the start never reaches the collector, so no later rule can bring it back. With little traffic, keep everything.

## Short-lived processes

Spans leave in batches. A command or job that exits at once loses the last batch. Await the shutdown call on success and on failure. In Node, `process.exit()` does not wait for it.
