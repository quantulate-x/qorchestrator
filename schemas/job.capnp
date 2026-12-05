@0xa7d91f4c83b260e5;

using QCI = import "/qci.capnp";

# QOrchestrator job-control protocol v1.
# Circuit semantics are imported from the canonical QCI schema.

struct JobRequest {
  protocolVersion @0 :UInt16;
  # Transport-level correlation ID; independent of durable jobId.
  requestId @5 :UInt64;

  union {
    submit @1 :JobSubmission;
    cancel @2 :JobControl;
    queryStatus @3 :JobControl;
    queryResult @4 :JobControl;
  }
}

struct JobSubmission {
  # Stable caller-generated identity and idempotency key.
  jobId @0 :Text;
  submittedAtUnixMs @1 :UInt64;
  circuit @2 :QCI.Circuit;
  execution @3 :ExecutionRequest;
  backendSelection @4 :BackendSelection;
  maxAttempts @5 :UInt32;
}

struct ExecutionRequest {
  seed @0 :UInt64;

  union {
    stateVector @1 :Void;
    trajectory @2 :Void;
    shots @3 :ShotRequest;
  }
}

struct ShotRequest {
  count @0 :UInt64;
  output @1 :ShotOutput;
}

enum ShotOutput {
  detailed @0;
  aggregatedCounts @1;
}

struct BackendSelection {
  union {
    automatic @0 :Void;
    explicit @1 :Text;
  }
}

struct JobControl {
  jobId @0 :Text;
}

struct JobReply {
  protocolVersion @0 :UInt16;
  # Echoes JobRequest.requestId for multiplexed Port calls.
  requestId @6 :UInt64;

  union {
    accepted @1 :JobAccepted;
    status @2 :JobStatus;
    rejected @3 :JobRejected;
    result @4 :JobResult;
    resultUnavailable @5 :JobResultUnavailable;
  }
}

struct JobAccepted {
  jobId @0 :Text;
  state @1 :JobState;
}

struct JobStatus {
  jobId @0 :Text;
  state @1 :JobState;
  attempt @2 :UInt32;
  maxAttempts @3 :UInt32;
  updatedAtUnixMs @4 :UInt64;
  errorMessage @5 :Text;
}

enum JobState {
  queued @0;
  running @1;
  retryWait @2;
  completed @3;
  failed @4;
  cancelled @5;
}

struct JobRejected {
  code @0 :RejectionCode;
  message @1 :Text;
}

enum RejectionCode {
  invalidRequest @0;
  duplicateJobId @1;
  queueFull @2;
  unsupportedProtocolVersion @3;
  invalidCircuit @4;
  unsupportedExecutionRequest @5;
}

# The result payload preserves the semantic variants of QSim::ExecutionOutput.
# Large payloads may be represented by an out-of-line artifact descriptor;
# the descriptor does not itself define or imply a storage/transport mechanism.
struct JobResult {
  jobId @0 :Text;
  backendId @1 :Text;
  elapsedNanos @2 :UInt64;
  payload @3 :ResultPayload;
}

struct ResultPayload {
  union {
    stateVector @0 :StateVectorResult;
    trajectory @1 :TrajectoryResult;
    stabilizer @2 :StabilizerResult;
    shotResults @3 :ShotResults;
    shotCounts @4 :ShotCounts;
    external @5 :ExternalResultPayload;
  }
}

struct Complex64 {
  real @0 :Float64;
  imaginary @1 :Float64;
}

struct StateVectorResult {
  # Amplitudes are ordered by computational-basis index; QCI qubit 0 is LSB.
  amplitudes @0 :List(Complex64);
}

struct TrajectoryResult {
  state @0 :List(Complex64);
  classicalBits @1 :List(Bool);
  measurements @2 :List(MeasurementResult);
}

struct StabilizerResult {
  classicalBits @0 :List(Bool);
  measurements @1 :List(MeasurementResult);
  # Diagnostic representation, not a QCI state serialization format.
  stabilizerGenerators @2 :List(Text);
}

struct MeasurementResult {
  operationIndex @0 :UInt64;
  qubit @1 :UInt32;
  target @2 :UInt32;
  value @3 :Bool;
}

struct ShotResults {
  # Preserves QSim shot order.
  results @0 :List(StabilizerResult);
}

struct ShotCounts {
  shots @0 :UInt64;
  # One entry per observed full classical-register value.
  # Entries are ordered lexicographically by classicalBits; bit index 0 first.
  counts @1 :List(ShotCountEntry);
}

struct ShotCountEntry {
  classicalBits @0 :List(Bool);
  count @1 :UInt64;
}

struct ExternalResultPayload {
  # Opaque identifier scoped to the negotiated data-plane provider; never a path.
  artifactId @0 :Text;
  byteLength @1 :UInt64;
  # SHA-256 digest of the exact artifact bytes; must contain 32 bytes.
  sha256 @2 :Data;
  # Explicit, versioned codec identifier. No codec is standardized by protocol v1.
  codecId @3 :Text;
}

struct JobResultUnavailable {
  reason @0 :ResultUnavailableReason;
  message @1 :Text;
}

enum ResultUnavailableReason {
  unknownJob @0;
  notCompleted @1;
  executionFailed @2;
  cancelled @3;
  expired @4;
}
