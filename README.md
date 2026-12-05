# Quantulate-X QOrchestrator

Elixir/OTP job orchestration for Quantulate-X.

QOrchestrator owns job lifecycle and coordination. It does not implement quantum simulation, backend selection, or local CPU batch execution.

## Responsibilities

- Durable local job records and lifecycle transitions.
- Bounded scheduling with explicit concurrency limits.
- Isolated worker tasks supervised by OTP.
- Bounded retries with exponential delay.
- Cancellation at the orchestration boundary.
- Recovery of queued, retry-waiting, and interrupted running jobs after scheduler restart.
- An executor behaviour for adapters that invoke QPlanner/QSim or remote workers.

## Current implementation: v0.1

**CI:** Passing — [GitHub Actions run #176](https://github.com/quantulate-x/qorchestrator/actions/runs/47511708014)

The first vertical slice is a **single-node** OTP application:

- `QOrchestrator.Store` persists Elixir job terms in a local DETS table and synchronizes writes.
- `QOrchestrator.Scheduler` enforces both an active-task limit and a maximum pending-queue length, rejecting new submissions with `:queue_full` when backpressured.
- `QOrchestrator.RuntimeSupervisor` uses `:one_for_all` for the Task.Supervisor and Scheduler. If the scheduler fails, the task supervisor is restarted too, terminating its in-flight tasks before the scheduler reconstructs work from persisted records. A fault-injection integration test verifies this restart and recovery path.
- A running job is recovered as queued. Its attempt count is retained and the next dispatch increments it.
- A retry is persisted as `:retry_wait`; the retry timer is reconstructed as immediate queued work after a process restart.
- Terminal states are `:completed`, `:failed`, and `:cancelled`.

This is not a distributed or highly available database. DETS is local-node storage; it does not replicate records, provide multi-node consensus, or protect against loss of the host's storage. The current queue is single-scheduler and single-node. Do not run multiple application instances against the same DETS file.

## Quick start

Set the executor adapter and scheduler limits in application configuration:

```elixir
config :qorchestrator,
  executor: MyApp.QSimExecutor,
  max_concurrency: 8,
  max_queue_size: 10_000,
  retry_base_ms: 100
```

The adapter implements:

```elixir
defmodule MyApp.QSimExecutor do
  @behaviour QOrchestrator.Executor

  @impl true
  def run(job_id, payload, attempt) do
    # Convert the versioned job payload to QCI, plan with QPlanner,
    # then dispatch the selected request to QSim/Parallel.
    # Use job_id as the downstream idempotency key.
    {:ok, %{accepted_attempt: attempt, payload: payload}}
  end
end
```

Create and submit a job:

```elixir
{:ok, job} = QOrchestrator.Job.new("job-0001", %{circuit_ref: "artifact-123"})
{:ok, queued} = QOrchestrator.Scheduler.submit(QOrchestrator.Scheduler, job)
{:ok, current} = QOrchestrator.Scheduler.get(QOrchestrator.Scheduler, queued.id)
```

Cancel a non-terminal job:

```elixir
{:ok, cancelled} = QOrchestrator.Scheduler.cancel(QOrchestrator.Scheduler, "job-0001")
```

The default executor is deliberately unconfigured and returns an error. QOrchestrator must not pretend that a QSim integration exists before the cross-language payload and process boundary are implemented.

## Wire schema status

The Cap'n Proto schema is in `schemas/job.capnp`. It imports QCI 1.0 from the exact revision recorded in `schemas/qci.commit`. It describes submit/cancel/status/result queries, QSim execution modes and seeds, QPlanner Auto/Explicit backend selection, and result variants matching QSim's execution output.

State vectors and trajectories use explicit real/imaginary Float64 amplitudes. Detailed shots preserve shot order; aggregated counts preserve complete classical-register bit vectors. Large payloads have an opaque artifact-reference envelope, but protocol v1 does not standardize a blob codec or storage transport. CI compiles this schema against the pinned QCI schema, builds the generated Rust bindings in `rust/`, and runs Rust Cap'n Proto round-trip tests for submit, cancel, queryStatus, and queryResult request variants, plus every result payload variant: state vectors, trajectories, stabilizer diagnostics, ordered detailed shots, aggregated counts, and external artifact descriptors. These tests verify complex amplitudes, measurement metadata, classical-register bit ordering, shot order, and artifact integrity metadata. An isolated CI prototype generates BEAM modules for both schemas with the pinned `kaos/ecapnp` revision and exercises them from Elixir 1.17.3 / OTP 27.2. Bidirectional `queryResult` fixtures verify Rust → BEAM decoding and BEAM → Rust decoding. BEAM-produced `JobRequest.submit`, `cancel`, and `queryStatus` fixtures are decoded by Rust, including their distinct union arms and job IDs. BEAM-produced `JobReply.accepted`, `status`, `rejected`, and `resultUnavailable` fixtures are also decoded by Rust with their enum discriminants and payload metadata checked. BEAM-to-Rust result-payload coverage now includes `trajectory`, `stabilizer`, `shotResults`, `shotCounts`, and `external`, including measurement fields, classical-bit ordering, shot counts, opaque artifact metadata, and 32-byte SHA-256 digests. The pinned BEAM parser probe also checks that incomplete segment tables/bodies remain incomplete rather than being accepted; this is not a substitute for bounded parsing. A Rust-produced `JobReply.result.stateVector` fixture also verifies BEAM decoding of nested structs, a result union, a `List(Complex64)`, and Float64 values; an Elixir-produced StateVector result is decoded by Rust. This remains an evaluation prototype only: `ecapnp` is not a production dependency, and its parser has not been qualified for malformed-input handling or bounded traversal/allocation. Separately, `tools/capnpc-elixir` now implements the official `capnp compile` plugin entry point. It consumes the compiler's standard `CodeGeneratorRequest` using the Rust crate's bundled `schema_capnp` bindings and emits deterministic Elixir schema-metadata modules into the compiler-selected output directory. CI invokes it against both QCI and QOrchestrator schemas and compiles the generated Elixir modules. The generated metadata now includes Struct data/pointer word counts, discriminant layout, field code order/discriminants, Slot offsets and field type tags. It is still metadata rather than field-specialized readers/builders: enum enumerants, referenced type IDs, default values, nested-scope handling, and the BEAM Cap'n Proto wire runtime remain unfinished. The expanded CI probe exercises the currently implemented request/reply variants, but it does not make `ecapnp` suitable for production. The in-process Elixir scheduler still stores local Erlang terms.

## Port framing primitive

The Rust protocol crate exposes `qorchestrator_protocol::transport::{read_frame, write_frame}` for the future supervised BEAM Port boundary. Each frame uses a four-byte big-endian length prefix, matching Erlang Port `{packet, 4}`, followed by exactly one standard Cap'n Proto serialized message. The codec rejects empty frames, truncated headers/bodies, and frames larger than 64 MiB before allocating the payload buffer. Rust tests also round-trip an actual Cap'n Proto `JobRequest` through this frame codec. CI run #104 passes both the BEAM interoperability probe and the Rust frame/protocol tests, including submit/cancel/queryStatus Rust coverage and BEAM-to-Rust submit decoding. The Elixir `QOrchestrator.Transport.Port` owner and its `one_for_one` supervisor now provide packet-4 process I/O, serialized writes, requestId correlation, per-call deadlines, late-reply discard, pending-call failure on sidecar exit, and owner restart. The BEAM Port owner parses the same packet-4 wire framing in raw mode and rejects an oversized length header before buffering the frame body. These mechanics are tested with a deliberately simple echo process and a test-only codec; no production Cap'n Proto codec or Rust sidecar executable exists yet.

## Job and retry semantics

Executors return `{:ok, result}` or `{:error, reason}`. A raised exception or process exit is observed as a worker failure. Failures are retried until `max_attempts` is reached; delay grows exponentially from `retry_base_ms`.

Executors may be invoked more than once. A worker can finish an external side effect and crash before QOrchestrator persists completion. Therefore **exactly-once execution is not guaranteed**. Adapters must use the stable job ID as an idempotency key where the downstream system supports it. Results and payloads must remain reasonably small because they are stored as local Erlang terms.

Cancellation kills the local task process. It cannot guarantee rollback of external work already accepted by QSim or a remote service. A future distributed protocol must define cancellation acknowledgement and terminal-state arbitration.

## Component boundaries

- QCI remains the canonical circuit model.
- QPlanner selects a compatible backend.
- QSim executes one request.
- Parallel provides bounded in-process Rust execution for independent jobs.
- QOrchestrator manages job lifecycle, retry, cancellation, and worker supervision around those components.
- q9x remains the user-facing CLI composition layer.

The current `QOrchestrator.Executor` is still an integration seam, not yet a runtime QPlanner/QSim bridge. `QOrchestrator.Transport.Port` is an injectable transport owner; it deliberately requires a codec implementation and does not bundle the unqualified `ecapnp` prototype. The Rust sidecar and production Cap'n Proto codec remain blocked on field-level generated readers/builders and a bounded BEAM wire runtime. The compiler-plugin direction is now selected; the generated metadata bootstrap is not yet a production codec. `QOrchestrator.Transport.CapnpFrame` now validates the standard Cap'n Proto segment table, segment count, aggregate body length, truncation, and trailing bytes before a schema reader is invoked; this is framing validation, not a substitute for pointer/traversal validation. JSON and Erlang External Term Format are not introduced as wire fallbacks.

## Development

Requires Elixir 1.17+ and OTP 27+.

```sh
mix deps.get
mix format
mix test
```

## Roadmap

1. **v0.1 — Single-node OTP core:** job persistence, bounded scheduler, task supervision, retries, cancellation, and restart recovery.
2. **v0.2 — Rust boundary:** field-specialized Elixir bindings and bounded BEAM Cap'n Proto runtime, Rust sidecar request loop, and QPlanner/QSim/Parallel adapter with full conformance and failure-injection tests.
3. **v0.3 — Multi-node execution:** node membership, leases, duplicate suppression, failure detection, and durable distributed coordination.
4. **v0.4 — RDMA data plane:** only after control protocol and buffer ownership contracts are stable.

No throughput, availability, or speedup target is claimed until measured under a reproducible workload.
