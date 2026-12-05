 [rust_fixture_path, beam_fixture_path, statevector_fixture_path, beam_statevector_fixture_path | optional_submit_path] = System.argv()
beam_submit_fixture_path = List.first(optional_submit_path) || "/tmp/beam-submit.bin"
beam_cancel_fixture_path = Enum.at(optional_submit_path, 1) || "/tmp/beam-cancel.bin"
beam_status_fixture_path = Enum.at(optional_submit_path, 2) || "/tmp/beam-status.bin"
beam_accepted_path = Enum.at(optional_submit_path, 3) || "/tmp/beam-accepted.bin"
beam_job_status_path = Enum.at(optional_submit_path, 4) || "/tmp/beam-job-status.bin"
beam_rejected_path = Enum.at(optional_submit_path, 5) || "/tmp/beam-rejected.bin"
beam_unavailable_path = Enum.at(optional_submit_path, 6) || "/tmp/beam-unavailable.bin"

rust_bytes = File.read!(rust_fixture_path)
{:ok, rust_segments, <<>>} = :ecapnp_message.read(rust_bytes)
{:ok, rust_request} = :ecapnp.get_root(:"JobRequest", :job_capnp, rust_segments)

1 = :ecapnp.get(:protocolVersion, rust_request)
{:queryResult, rust_control} = :ecapnp.get(rust_request)
"rust-to-beam-fixture" = :ecapnp.get(:jobId, rust_control)

{:ok, beam_request} = :ecapnp.set_root(:"JobRequest", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, beam_request)
_ = :ecapnp.set({:queryResult, [{:jobId, "beam-to-rust-fixture"}]}, beam_request)

beam_bytes = :ecapnp_message.write(beam_request)
{:ok, beam_segments, <<>>} = :ecapnp_message.read(beam_bytes)
{:ok, decoded_beam_request} =
  :ecapnp.get_root(:"JobRequest", :job_capnp, beam_segments)

1 = :ecapnp.get(:protocolVersion, decoded_beam_request)
{:queryResult, beam_control} = :ecapnp.get(decoded_beam_request)
"beam-to-rust-fixture" = :ecapnp.get(:jobId, beam_control)

:ok = File.write(beam_fixture_path, beam_bytes)

statevector_bytes = File.read!(statevector_fixture_path)
{:ok, result_segments, <<>>} = :ecapnp_message.read(statevector_bytes)
{:ok, reply} = :ecapnp.get_root(:"JobReply", :job_capnp, result_segments)

1 = :ecapnp.get(:protocolVersion, reply)
{:result, result} = :ecapnp.get(reply)
"rust-statevector-fixture" = :ecapnp.get(:jobId, result)
"cpu.statevector" = :ecapnp.get(:backendId, result)
123 = :ecapnp.get(:elapsedNanos, result)

payload = :ecapnp.get(:payload, result)
{:stateVector, statevector} = :ecapnp.get(payload)
[amplitude_0, amplitude_1] = :ecapnp.get(:amplitudes, statevector)
true = :ecapnp.get(:real, amplitude_0) == 1.0
true = :ecapnp.get(:imaginary, amplitude_0) == 0.0
true = :ecapnp.get(:real, amplitude_1) == 0.0
true = :ecapnp.get(:imaginary, amplitude_1) == 0.5

{:ok, beam_reply} = :ecapnp.set_root(:"JobReply", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, beam_reply)
beam_result = :ecapnp.init(:result, :"JobResult", beam_reply)
:ok = :ecapnp.set(:jobId, "beam-statevector-fixture", beam_result)
:ok = :ecapnp.set(:backendId, "cpu.statevector", beam_result)
:ok = :ecapnp.set(:elapsedNanos, 456, beam_result)

beam_payload = :ecapnp.init(:payload, :"ResultPayload", beam_result)
beam_statevector = :ecapnp.init(:stateVector, :"StateVectorResult", beam_payload)
_ = :ecapnp.set(:amplitudes, 2, beam_statevector)
[amplitude_0, amplitude_1] = :ecapnp.get(:amplitudes, beam_statevector)
:ok = :ecapnp.set(:real, 0.5, amplitude_0)
:ok = :ecapnp.set(:imaginary, 0.0, amplitude_0)
:ok = :ecapnp.set(:real, 0.0, amplitude_1)
:ok = :ecapnp.set(:imaginary, -0.5, amplitude_1)

:ok = File.write(beam_statevector_fixture_path, :ecapnp_message.write(beam_reply))


{:ok, beam_submit} = :ecapnp.set_root(:"JobRequest", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, beam_submit)
beam_submission = :ecapnp.init(:submit, :"JobSubmission", beam_submit)
:ok = :ecapnp.set(:jobId, "beam-submit-fixture", beam_submission)
:ok = :ecapnp.set(:submittedAtUnixMs, 1_800_000_000_000, beam_submission)
:ok = :ecapnp.set(:maxAttempts, 4, beam_submission)

beam_circuit = :ecapnp.init(:circuit, :"Circuit", beam_submission)
:ok = :ecapnp.set(:irVersion, "1.0", beam_circuit)
:ok = :ecapnp.set(:numQubits, 2, beam_circuit)
:ok = :ecapnp.set(:numClbits, 1, beam_circuit)
_ = :ecapnp.set(:operations, 0, beam_circuit)

beam_execution = :ecapnp.init(:execution, :"ExecutionRequest", beam_submission)
:ok = :ecapnp.set(:seed, 99, beam_execution)
_ = :ecapnp.set({:stateVector, []}, beam_execution)

beam_backend = :ecapnp.init(:backendSelection, :"BackendSelection", beam_submission)
_ = :ecapnp.set({:automatic, []}, beam_backend)
:ok = File.write(beam_submit_fixture_path, :ecapnp_message.write(beam_submit))


{:ok, beam_cancel} = :ecapnp.set_root(:"JobRequest", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, beam_cancel)
_ = :ecapnp.set({:cancel, [{:jobId, "beam-cancel-fixture"}]}, beam_cancel)
:ok = File.write(beam_cancel_fixture_path, :ecapnp_message.write(beam_cancel))

{:ok, beam_status} = :ecapnp.set_root(:"JobRequest", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, beam_status)
_ = :ecapnp.set({:queryStatus, [{:jobId, "beam-status-fixture"}]}, beam_status)
:ok = File.write(beam_status_fixture_path, :ecapnp_message.write(beam_status))


{:ok, accepted_reply} = :ecapnp.set_root(:"JobReply", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, accepted_reply)
accepted = :ecapnp.init(:accepted, :"JobAccepted", accepted_reply)
:ok = :ecapnp.set(:jobId, "beam-accepted-fixture", accepted)
:ok = :ecapnp.set(:state, :queued, accepted)
:ok = File.write(beam_accepted_path, :ecapnp_message.write(accepted_reply))

{:ok, status_reply} = :ecapnp.set_root(:"JobReply", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, status_reply)
status = :ecapnp.init(:status, :"JobStatus", status_reply)
:ok = :ecapnp.set(:jobId, "beam-job-status-fixture", status)
:ok = :ecapnp.set(:state, :retryWait, status)
:ok = :ecapnp.set(:attempt, 2, status)
:ok = :ecapnp.set(:maxAttempts, 5, status)
:ok = :ecapnp.set(:updatedAtUnixMs, 1_800_000_000_123, status)
:ok = :ecapnp.set(:errorMessage, "transient backend failure", status)
:ok = File.write(beam_job_status_path, :ecapnp_message.write(status_reply))

{:ok, rejected_reply} = :ecapnp.set_root(:"JobReply", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, rejected_reply)
rejected = :ecapnp.init(:rejected, :"JobRejected", rejected_reply)
:ok = :ecapnp.set(:code, :queueFull, rejected)
:ok = :ecapnp.set(:message, "bounded queue is full", rejected)
:ok = File.write(beam_rejected_path, :ecapnp_message.write(rejected_reply))

{:ok, unavailable_reply} = :ecapnp.set_root(:"JobReply", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, unavailable_reply)
unavailable = :ecapnp.init(:resultUnavailable, :"JobResultUnavailable", unavailable_reply)
:ok = :ecapnp.set(:reason, :notCompleted, unavailable)
:ok = :ecapnp.set(:message, "job has not completed", unavailable)
:ok = File.write(beam_unavailable_path, :ecapnp_message.write(unavailable_reply))

IO.puts("BEAM encoded accepted/status/rejected/resultUnavailable replies for Rust")
