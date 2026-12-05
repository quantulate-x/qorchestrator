 [rust_fixture_path, beam_fixture_path, statevector_fixture_path, beam_statevector_fixture_path | optional_submit_path] = System.argv()
beam_submit_fixture_path = List.first(optional_submit_path) || "/tmp/beam-submit.bin"
beam_cancel_fixture_path = Enum.at(optional_submit_path, 1) || "/tmp/beam-cancel.bin"
beam_status_fixture_path = Enum.at(optional_submit_path, 2) || "/tmp/beam-status.bin"
beam_accepted_path = Enum.at(optional_submit_path, 3) || "/tmp/beam-accepted.bin"
beam_job_status_path = Enum.at(optional_submit_path, 4) || "/tmp/beam-job-status.bin"
beam_rejected_path = Enum.at(optional_submit_path, 5) || "/tmp/beam-rejected.bin"
beam_unavailable_path = Enum.at(optional_submit_path, 6) || "/tmp/beam-unavailable.bin"
beam_trajectory_path = Enum.at(optional_submit_path, 7) || "/tmp/beam-trajectory.bin"
beam_stabilizer_path = Enum.at(optional_submit_path, 8) || "/tmp/beam-stabilizer.bin"
beam_shot_results_path = Enum.at(optional_submit_path, 9) || "/tmp/beam-shot-results.bin"
beam_shot_counts_path = Enum.at(optional_submit_path, 10) || "/tmp/beam-shot-counts.bin"
beam_external_path = Enum.at(optional_submit_path, 11) || "/tmp/beam-external.bin"


# The pinned third-party parser reports incomplete segment tables and bodies
# as continuations. Keep these cases in CI; production must still apply an
# outer byte-size cap before calling this parser.
{:cont, _} = :ecapnp_message.read(<<0, 0>>)
{:cont, _} = :ecapnp_message.read(<<0::little-32, 4::little-32>>)
{:cont, _} = :ecapnp_message.read(<<0xFFFF_FFFF::little-32>>)

rust_bytes = File.read!(rust_fixture_path)
{:ok, rust_segments, <<>>} = :ecapnp_message.read(rust_bytes)
{:ok, rust_request} = :ecapnp.get_root(:"JobRequest", :job_capnp, rust_segments)

1 = :ecapnp.get(:protocolVersion, rust_request)
0x1020_3040_5060_7080 = :ecapnp.get(:requestId, rust_request)
{:queryResult, rust_control} = :ecapnp.get(rust_request)
"rust-to-beam-fixture" = :ecapnp.get(:jobId, rust_control)

{:ok, beam_request} = :ecapnp.set_root(:"JobRequest", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, beam_request)
:ok = :ecapnp.set(:requestId, 0x8877_6655_4433_2211, beam_request)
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
0x1122_3344_5566_7788 = :ecapnp.get(:requestId, reply)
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
:ok = :ecapnp.set(:requestId, 0x99AA_BBCC_DDEE_FF00, beam_reply)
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
_ = :ecapnp.set(:state, :queued, accepted)
:ok = File.write(beam_accepted_path, :ecapnp_message.write(accepted_reply))

{:ok, status_reply} = :ecapnp.set_root(:"JobReply", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, status_reply)
status = :ecapnp.init(:status, :"JobStatus", status_reply)
:ok = :ecapnp.set(:jobId, "beam-job-status-fixture", status)
_ = :ecapnp.set(:state, :retryWait, status)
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


{:ok, trajectory_reply} = :ecapnp.set_root(:"JobReply", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, trajectory_reply)
trajectory_result = :ecapnp.init(:result, :"JobResult", trajectory_reply)
:ok = :ecapnp.set(:jobId, "beam-trajectory-fixture", trajectory_result)
:ok = :ecapnp.set(:backendId, "cpu.trajectory", trajectory_result)
:ok = :ecapnp.set(:elapsedNanos, 789, trajectory_result)
trajectory = :ecapnp.init(:trajectory, :"TrajectoryResult", :ecapnp.init(:payload, :"ResultPayload", trajectory_result))
_ = :ecapnp.set(:state, 2, trajectory)
[state0, state1] = :ecapnp.get(:state, trajectory)
:ok = :ecapnp.set(:real, 0.25, state0)
:ok = :ecapnp.set(:imaginary, 0.0, state0)
:ok = :ecapnp.set(:real, 0.0, state1)
:ok = :ecapnp.set(:imaginary, 0.75, state1)
:ok = :ecapnp.set(:classicalBits, [false, true], trajectory)
_ = :ecapnp.set(:measurements, 1, trajectory)
[m0] = :ecapnp.get(:measurements, trajectory)
:ok = :ecapnp.set(:operationIndex, 7, m0)
:ok = :ecapnp.set(:qubit, 1, m0)
:ok = :ecapnp.set(:target, 0, m0)
:ok = :ecapnp.set(:value, true, m0)
:ok = File.write(beam_trajectory_path, :ecapnp_message.write(trajectory_reply))

{:ok, stabilizer_reply} = :ecapnp.set_root(:"JobReply", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, stabilizer_reply)
stabilizer_result = :ecapnp.init(:result, :"JobResult", stabilizer_reply)
:ok = :ecapnp.set(:jobId, "beam-stabilizer-fixture", stabilizer_result)
:ok = :ecapnp.set(:backendId, "cpu.stabilizer", stabilizer_result)
stabilizer = :ecapnp.init(:stabilizer, :"StabilizerResult", :ecapnp.init(:payload, :"ResultPayload", stabilizer_result))
:ok = :ecapnp.set(:classicalBits, [true], stabilizer)
_ = :ecapnp.set(:measurements, 1, stabilizer)
[sm] = :ecapnp.get(:measurements, stabilizer)
:ok = :ecapnp.set(:operationIndex, 3, sm)
:ok = :ecapnp.set(:qubit, 0, sm)
:ok = :ecapnp.set(:target, 0, sm)
:ok = :ecapnp.set(:value, true, sm)
:ok = :ecapnp.set(:stabilizerGenerators, ["+Z0"], stabilizer)
:ok = File.write(beam_stabilizer_path, :ecapnp_message.write(stabilizer_reply))

{:ok, shot_reply} = :ecapnp.set_root(:"JobReply", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, shot_reply)
shot_result = :ecapnp.init(:result, :"JobResult", shot_reply)
:ok = :ecapnp.set(:jobId, "beam-shot-results-fixture", shot_result)
shot_results = :ecapnp.init(:shotResults, :"ShotResults", :ecapnp.init(:payload, :"ResultPayload", shot_result))
_ = :ecapnp.set(:results, 1, shot_results)
[shot] = :ecapnp.get(:results, shot_results)
:ok = :ecapnp.set(:classicalBits, [false], shot)
_ = :ecapnp.set(:measurements, 0, shot)
:ok = :ecapnp.set(:stabilizerGenerators, ["+Z0"], shot)
:ok = File.write(beam_shot_results_path, :ecapnp_message.write(shot_reply))

{:ok, counts_reply} = :ecapnp.set_root(:"JobReply", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, counts_reply)
counts_result = :ecapnp.init(:result, :"JobResult", counts_reply)
:ok = :ecapnp.set(:jobId, "beam-shot-counts-fixture", counts_result)
counts = :ecapnp.init(:shotCounts, :"ShotCounts", :ecapnp.init(:payload, :"ResultPayload", counts_result))
:ok = :ecapnp.set(:shots, 12, counts)
_ = :ecapnp.set(:counts, 1, counts)
[entry] = :ecapnp.get(:counts, counts)
:ok = :ecapnp.set(:classicalBits, [false, true], entry)
:ok = :ecapnp.set(:count, 12, entry)
:ok = File.write(beam_shot_counts_path, :ecapnp_message.write(counts_reply))

{:ok, external_reply} = :ecapnp.set_root(:"JobReply", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, external_reply)
external_result = :ecapnp.init(:result, :"JobResult", external_reply)
:ok = :ecapnp.set(:jobId, "beam-external-fixture", external_result)
:ok = :ecapnp.set(:backendId, "vendor.remote", external_result)
external = :ecapnp.init(:external, :"ExternalResultPayload", :ecapnp.init(:payload, :"ResultPayload", external_result))
:ok = :ecapnp.set(:artifactId, "artifact-opaque-001", external)
:ok = :ecapnp.set(:byteLength, 4096, external)
:ok = :ecapnp.set(:sha256, :binary.copy(<<0xAB>>, 32), external)
:ok = :ecapnp.set(:codecId, "application/vnd.quantulatex.test-v1", external)
:ok = File.write(beam_external_path, :ecapnp_message.write(external_reply))

IO.puts("BEAM encoded control and all result payload variants for Rust")
