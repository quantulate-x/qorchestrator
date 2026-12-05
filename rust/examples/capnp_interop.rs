use std::{env, error::Error, fs, io::Cursor};

use quosep_qorchestrator_protocol::job_capnp;

fn write_request(path: &str) -> Result<(), Box<dyn Error>> {
    let mut message = capnp::message::Builder::new_default();
    {
        let mut request = message.init_root::<job_capnp::job_request::Builder>();
        request.set_protocol_version(1);
        request.set_request_id(0x1020_3040_5060_7080);
        request
            .reborrow()
            .init_query_result()
            .set_job_id("rust-to-beam-fixture");
    }

    let mut bytes = Vec::new();
    capnp::serialize::write_message(&mut bytes, &message)?;
    fs::write(path, bytes)?;
    Ok(())
}

fn write_statevector_reply(path: &str) -> Result<(), Box<dyn Error>> {
    let mut message = capnp::message::Builder::new_default();
    {
        let mut reply = message.init_root::<job_capnp::job_reply::Builder>();
        reply.set_protocol_version(1);
        reply.set_request_id(0x1122_3344_5566_7788);

        let mut result = reply.reborrow().init_result();
        result.set_job_id("rust-statevector-fixture");
        result.set_backend_id("cpu.statevector");
        result.set_elapsed_nanos(123);

        let mut amplitudes = result
            .reborrow()
            .init_payload()
            .init_state_vector()
            .init_amplitudes(2);
        amplitudes.reborrow().get(0).set_real(1.0);
        amplitudes.reborrow().get(0).set_imaginary(0.0);
        amplitudes.reborrow().get(1).set_real(0.0);
        amplitudes.reborrow().get(1).set_imaginary(0.5);
    }

    let mut bytes = Vec::new();
    capnp::serialize::write_message(&mut bytes, &message)?;
    fs::write(path, bytes)?;
    Ok(())
}

fn read_request(path: &str) -> Result<(), Box<dyn Error>> {
    let bytes = fs::read(path)?;
    let reader = capnp::serialize::read_message(
        &mut Cursor::new(bytes),
        capnp::message::ReaderOptions::new(),
    )?;
    let request = reader.get_root::<job_capnp::job_request::Reader>()?;

    if request.get_protocol_version() != 1 {
        return Err("unexpected protocol version".into());
    }

    if request.get_request_id() != 0x8877_6655_4433_2211 {
        return Err("unexpected request correlation ID".into());
    }

    match request.which()? {
        job_capnp::job_request::Which::QueryResult(control) => {
            let control = control?;
            let job_id = control.get_job_id()?;
            if job_id != "beam-to-rust-fixture" {
                return Err(format!("unexpected job id: {job_id:?}").into());
            }
        }
        _ => return Err("expected queryResult request".into()),
    }

    println!("Rust decoded BEAM Cap'n Proto JobRequest");
    Ok(())
}

fn read_statevector_reply(path: &str) -> Result<(), Box<dyn Error>> {
    let bytes = fs::read(path)?;
    let reader = capnp::serialize::read_message(
        &mut Cursor::new(bytes),
        capnp::message::ReaderOptions::new(),
    )?;
    let reply = reader.get_root::<job_capnp::job_reply::Reader>()?;

    if reply.get_protocol_version() != 1 {
        return Err("unexpected protocol version".into());
    }

    if reply.get_request_id() != 0x99AA_BBCC_DDEE_FF00 {
        return Err("unexpected reply correlation ID".into());
    }

    let result = match reply.which()? {
        job_capnp::job_reply::Which::Result(result) => result?,
        _ => return Err("expected result reply".into()),
    };

    if result.get_job_id()? != "beam-statevector-fixture"
        || result.get_backend_id()? != "cpu.statevector"
        || result.get_elapsed_nanos() != 456
    {
        return Err("unexpected state-vector result metadata".into());
    }

    let statevector = match result.get_payload()?.which()? {
        job_capnp::result_payload::Which::StateVector(value) => value?,
        _ => return Err("expected state-vector payload".into()),
    };
    let amplitudes = statevector.get_amplitudes()?;

    if amplitudes.len() != 2
        || amplitudes.get(0).get_real() != 0.5
        || amplitudes.get(0).get_imaginary() != 0.0
        || amplitudes.get(1).get_real() != 0.0
        || amplitudes.get(1).get_imaginary() != -0.5
    {
        return Err("unexpected state-vector amplitudes".into());
    }

    println!("Rust decoded BEAM Cap'n Proto JobReply.result.stateVector");
    Ok(())
}


fn read_submit_request(path: &str) -> Result<(), Box<dyn Error>> {
    let bytes = fs::read(path)?;
    let reader = capnp::serialize::read_message(
        &mut Cursor::new(bytes),
        capnp::message::ReaderOptions::new(),
    )?;
    let request = reader.get_root::<job_capnp::job_request::Reader>()?;
    if request.get_protocol_version() != 1 {
        return Err("unexpected protocol version".into());
    }
    let submission = match request.which()? {
        job_capnp::job_request::Which::Submit(value) => value?,
        _ => return Err("expected submit request".into()),
    };
    if submission.get_job_id()? != "beam-submit-fixture"
        || submission.get_submitted_at_unix_ms() != 1_800_000_000_000
        || submission.get_max_attempts() != 4
    {
        return Err("unexpected submit metadata".into());
    }
    let circuit = submission.get_circuit()?;
    if circuit.get_ir_version()? != "1.0"
        || circuit.get_num_qubits() != 2
        || circuit.get_num_clbits() != 1
        || !circuit.get_operations()?.is_empty()
    {
        return Err("unexpected QCI circuit".into());
    }
    let execution = submission.get_execution()?;
    if execution.get_seed() != 99
        || !matches!(execution.which()?, job_capnp::execution_request::Which::StateVector(()))
    {
        return Err("unexpected execution request".into());
    }
    if !matches!(
        submission.get_backend_selection()?.which()?,
        job_capnp::backend_selection::Which::Automatic(())
    ) {
        return Err("expected automatic backend selection".into());
    }
    println!("Rust decoded BEAM Cap'n Proto JobRequest.submit");
    Ok(())
}


fn read_control_request(path: &str, expect_cancel: bool) -> Result<(), Box<dyn Error>> {
    let bytes = fs::read(path)?;
    let reader = capnp::serialize::read_message(
        &mut Cursor::new(bytes),
        capnp::message::ReaderOptions::new(),
    )?;
    let request = reader.get_root::<job_capnp::job_request::Reader>()?;
    if request.get_protocol_version() != 1 {
        return Err("unexpected protocol version".into());
    }
    let (control, expected_id) = if expect_cancel {
        match request.which()? {
            job_capnp::job_request::Which::Cancel(value) => (value?, "beam-cancel-fixture"),
            _ => return Err("expected cancel request".into()),
        }
    } else {
        match request.which()? {
            job_capnp::job_request::Which::QueryStatus(value) => (value?, "beam-status-fixture"),
            _ => return Err("expected queryStatus request".into()),
        }
    };
    if control.get_job_id()? != expected_id {
        return Err("unexpected control job id".into());
    }
    println!("Rust decoded BEAM Cap'n Proto {}", if expect_cancel { "JobRequest.cancel" } else { "JobRequest.queryStatus" });
    Ok(())
}


fn read_reply_control(path: &str, variant: &str) -> Result<(), Box<dyn Error>> {
    let bytes = fs::read(path)?;
    let reader = capnp::serialize::read_message(
        &mut Cursor::new(bytes),
        capnp::message::ReaderOptions::new(),
    )?;
    let reply = reader.get_root::<job_capnp::job_reply::Reader>()?;
    if reply.get_protocol_version() != 1 {
        return Err("unexpected protocol version".into());
    }
    match (variant, reply.which()?) {
        ("accepted", job_capnp::job_reply::Which::Accepted(value)) => {
            let value = value?;
            if value.get_job_id()? != "beam-accepted-fixture"
                || value.get_state()? as u16 != 0
            {
                return Err("unexpected accepted reply".into());
            }
        }
        ("status", job_capnp::job_reply::Which::Status(value)) => {
            let value = value?;
            if value.get_job_id()? != "beam-job-status-fixture"
                || value.get_state()? as u16 != 2
                || value.get_attempt() != 2
                || value.get_max_attempts() != 5
                || value.get_updated_at_unix_ms() != 1_800_000_000_123
                || value.get_error_message()? != "transient backend failure"
            {
                return Err("unexpected status reply".into());
            }
        }
        ("rejected", job_capnp::job_reply::Which::Rejected(value)) => {
            let value = value?;
            if value.get_code()? as u16 != 2
                || value.get_message()? != "bounded queue is full"
            {
                return Err("unexpected rejected reply".into());
            }
        }
        ("unavailable", job_capnp::job_reply::Which::ResultUnavailable(value)) => {
            let value = value?;
            if value.get_reason()? as u16 != 1
                || value.get_message()? != "job has not completed"
            {
                return Err("unexpected resultUnavailable reply".into());
            }
        }
        _ => return Err(format!("unexpected JobReply variant: {variant}").into()),
    }
    println!("Rust decoded BEAM Cap'n Proto JobReply.{variant}");
    Ok(())
}


fn read_result_payload(path: &str, variant: &str) -> Result<(), Box<dyn Error>> {
    let bytes = fs::read(path)?;
    let reader = capnp::serialize::read_message(
        &mut Cursor::new(bytes),
        capnp::message::ReaderOptions::new(),
    )?;
    let reply = reader.get_root::<job_capnp::job_reply::Reader>()?;
    if reply.get_protocol_version() != 1 {
        return Err("unexpected protocol version".into());
    }
    let result = match reply.which()? {
        job_capnp::job_reply::Which::Result(value) => value?,
        _ => return Err("expected result reply".into()),
    };
    let payload = result.get_payload()?;
    match (variant, payload.which()?) {
        ("trajectory", job_capnp::result_payload::Which::Trajectory(value)) => {
            let value = value?;
            if result.get_job_id()? != "beam-trajectory-fixture"
                || result.get_backend_id()? != "cpu.trajectory"
                || result.get_elapsed_nanos() != 789
            {
                return Err("unexpected trajectory metadata".into());
            }
            let state = value.get_state()?;
            let bits = value.get_classical_bits()?;
            let measurements = value.get_measurements()?;
            if state.len() != 2 || state.get(0).get_real() != 0.25
                || state.get(1).get_imaginary() != 0.75
                || bits.len() != 2 || bits.get(0) || !bits.get(1)
                || measurements.len() != 1
                || measurements.get(0).get_operation_index() != 7
                || measurements.get(0).get_qubit() != 1
                || measurements.get(0).get_target() != 0
                || !measurements.get(0).get_value()
            { return Err("unexpected trajectory payload".into()); }
        }
        ("stabilizer", job_capnp::result_payload::Which::Stabilizer(value)) => {
            let value = value?;
            let bits = value.get_classical_bits()?;
            let measurements = value.get_measurements()?;
            let generators = value.get_stabilizer_generators()?;
            if result.get_job_id()? != "beam-stabilizer-fixture"
                || bits.len() != 1 || !bits.get(0)
                || measurements.len() != 1
                || measurements.get(0).get_operation_index() != 3
                || generators.len() != 1 || generators.get(0)? != "+Z0"
            { return Err("unexpected stabilizer payload".into()); }
        }
        ("shot-results", job_capnp::result_payload::Which::ShotResults(value)) => {
            let value = value?;
            let results = value.get_results()?;
            if result.get_job_id()? != "beam-shot-results-fixture" || results.len() != 1 {
                return Err("unexpected shot-results metadata".into());
            }
            let shot = results.get(0);
            let bits = shot.get_classical_bits()?;
            let generators = shot.get_stabilizer_generators()?;
            if bits.len() != 1 || bits.get(0) || shot.get_measurements()?.len() != 0
                || generators.len() != 1 || generators.get(0)? != "+Z0"
            { return Err("unexpected shot-results payload".into()); }
        }
        ("shot-counts", job_capnp::result_payload::Which::ShotCounts(value)) => {
            let value = value?;
            let counts = value.get_counts()?;
            if result.get_job_id()? != "beam-shot-counts-fixture"
                || value.get_shots() != 12 || counts.len() != 1
            { return Err("unexpected shot-counts metadata".into()); }
            let bits = counts.get(0).get_classical_bits()?;
            if bits.len() != 2 || bits.get(0) || !bits.get(1)
                || counts.get(0).get_count() != 12
            { return Err("unexpected shot-counts payload".into()); }
        }
        ("external", job_capnp::result_payload::Which::External(value)) => {
            let value = value?;
            let digest = value.get_sha256()?;
            if result.get_job_id()? != "beam-external-fixture"
                || result.get_backend_id()? != "vendor.remote"
                || value.get_artifact_id()? != "artifact-opaque-001"
                || value.get_byte_length() != 4096
                || digest.len() != 32 || digest.iter().any(|byte| *byte != 0xAB)
                || value.get_codec_id()? != "application/vnd.quantulatex.test-v1"
            { return Err("unexpected external payload".into()); }
        }
        _ => return Err(format!("unexpected result payload: {variant}").into()),
    }
    println!("Rust decoded BEAM Cap'n Proto JobReply.result.{variant}");
    Ok(())
}

fn main() -> Result<(), Box<dyn Error>> {
    let args: Vec<String> = env::args().collect();
    match args.get(1).map(String::as_str) {
        Some("write") => write_request(args.get(2).ok_or("missing output path")?),
        Some("read") => read_request(args.get(2).ok_or("missing input path")?),
        Some("read-submit") => read_submit_request(args.get(2).ok_or("missing input path")?),
        Some("read-cancel") => read_control_request(args.get(2).ok_or("missing input path")?, true),
        Some("read-status") => read_control_request(args.get(2).ok_or("missing input path")?, false),
        Some("read-accepted") => read_reply_control(args.get(2).ok_or("missing input path")?, "accepted"),
        Some("read-job-status") => read_reply_control(args.get(2).ok_or("missing input path")?, "status"),
        Some("read-rejected") => read_reply_control(args.get(2).ok_or("missing input path")?, "rejected"),
        Some("read-unavailable") => read_reply_control(args.get(2).ok_or("missing input path")?, "unavailable"),
        Some("read-trajectory") => read_result_payload(args.get(2).ok_or("missing input path")?, "trajectory"),
        Some("read-stabilizer") => read_result_payload(args.get(2).ok_or("missing input path")?, "stabilizer"),
        Some("read-shot-results") => read_result_payload(args.get(2).ok_or("missing input path")?, "shot-results"),
        Some("read-shot-counts") => read_result_payload(args.get(2).ok_or("missing input path")?, "shot-counts"),
        Some("read-external") => read_result_payload(args.get(2).ok_or("missing input path")?, "external"),
        Some("write-statevector") => {
            write_statevector_reply(args.get(2).ok_or("missing output path")?)
        }
        Some("read-statevector") => {
            read_statevector_reply(args.get(2).ok_or("missing input path")?)
        }
        _ => Err("usage: capnp_interop (write|read|read-submit|read-cancel|read-status|read-accepted|read-job-status|read-rejected|read-unavailable|read-trajectory|read-stabilizer|read-shot-results|read-shot-counts|read-external|write-statevector|read-statevector) PATH".into()),
    }
}
