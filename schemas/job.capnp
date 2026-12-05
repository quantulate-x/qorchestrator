@0xa7d91f4c83b260e5;

using QCI = import "/qci.capnp";

# QOrchestrator job-control protocol v1.
# Circuit semantics are imported from the canonical QCI schema.

struct JobRequest {
  protocolVersion @0 :UInt16;

  union {
    submit @1 :JobSubmission;
    cancel @2 :JobControl;
    queryStatus @3 :JobControl;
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

  union {
    accepted @1 :JobAccepted;
    status @2 :JobStatus;
    rejected @3 :JobRejected;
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
