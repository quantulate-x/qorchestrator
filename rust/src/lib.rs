//! Generated Cap'n Proto bindings for the QOrchestrator/QCI wire schemas.
//!
//! The QCI schema is vendored from the exact revision in `../schemas/qci.commit`.
//! Keep this crate limited to wire types; execution adapters belong in a separate layer.

pub mod transport;

pub mod qci_capnp {
    include!(concat!(env!("OUT_DIR"), "/qci_capnp.rs"));
}

pub mod job_capnp {
    include!(concat!(env!("OUT_DIR"), "/job_capnp.rs"));
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn query_result_request_round_trips() {
        let mut message = capnp::message::Builder::new_default();
        {
            let mut request = message.init_root::<job_capnp::job_request::Builder>();
            request.set_protocol_version(1);
            request
                .reborrow()
                .init_query_result()
                .set_job_id("job-round-trip");
        }

        let mut bytes = Vec::new();
        capnp::serialize::write_message(&mut bytes, &message).unwrap();
        let reader = capnp::serialize::read_message(
            &mut Cursor::new(bytes),
            capnp::message::ReaderOptions::new(),
        )
        .unwrap();
        let request = reader.get_root::<job_capnp::job_request::Reader>().unwrap();

        assert_eq!(request.get_protocol_version(), 1);
        let control = match request.which().unwrap() {
            job_capnp::job_request::Which::QueryResult(control) => control.unwrap(),
            _ => panic!("expected queryResult request"),
        };
        assert_eq!(control.get_job_id().unwrap(), "job-round-trip");
    }


    #[test]
    fn cancel_and_status_requests_round_trip_distinct_union_arms() {
        for (job_id, expected_cancel) in [("job-cancel", true), ("job-status", false)] {
            let mut message = capnp::message::Builder::new_default();
            {
                let mut request = message.init_root::<job_capnp::job_request::Builder>();
                request.set_protocol_version(1);
                if expected_cancel {
                    request
                        .reborrow()
                        .init_cancel()
                        .set_job_id(job_id);
                } else {
                    request
                        .reborrow()
                        .init_query_status()
                        .set_job_id(job_id);
                }
            }

            let mut bytes = Vec::new();
            capnp::serialize::write_message(&mut bytes, &message).unwrap();
            let reader = capnp::serialize::read_message(
                &mut Cursor::new(bytes),
                capnp::message::ReaderOptions::new(),
            )
            .unwrap();
            let request = reader.get_root::<job_capnp::job_request::Reader>().unwrap();
            assert_eq!(request.get_protocol_version(), 1);

            let control = match (expected_cancel, request.which().unwrap()) {
                (true, job_capnp::job_request::Which::Cancel(value)) => value.unwrap(),
                (false, job_capnp::job_request::Which::QueryStatus(value)) => value.unwrap(),
                _ => panic!("request decoded as the wrong union arm"),
            };
            assert_eq!(control.get_job_id().unwrap(), job_id);
        }
    }


    #[test]
    fn submit_request_round_trips_qci_circuit_and_execution_contract() {
        let mut message = capnp::message::Builder::new_default();
        {
            let mut request = message.init_root::<job_capnp::job_request::Builder>();
            request.set_protocol_version(1);
            let mut submission = request.reborrow().init_submit();
            submission.set_job_id("job-submit");
            submission.set_submitted_at_unix_ms(1_800_000_000_000);
            submission.set_max_attempts(4);

            let mut circuit = submission.reborrow().init_circuit();
            circuit.set_ir_version("1.0");
            circuit.set_num_qubits(2);
            circuit.set_num_clbits(1);
            circuit.init_operations(0);

            let mut execution = submission.reborrow().init_execution();
            execution.set_seed(99);
            execution.set_state_vector(());

            submission
                .reborrow()
                .init_backend_selection()
                .set_automatic(());
        }

        let mut bytes = Vec::new();
        capnp::serialize::write_message(&mut bytes, &message).unwrap();
        let reader = capnp::serialize::read_message(
            &mut Cursor::new(bytes),
            capnp::message::ReaderOptions::new(),
        )
        .unwrap();
        let request = reader.get_root::<job_capnp::job_request::Reader>().unwrap();
        assert_eq!(request.get_protocol_version(), 1);

        let submission = match request.which().unwrap() {
            job_capnp::job_request::Which::Submit(value) => value.unwrap(),
            _ => panic!("expected submit request"),
        };
        assert_eq!(submission.get_job_id().unwrap(), "job-submit");
        assert_eq!(submission.get_submitted_at_unix_ms(), 1_800_000_000_000);
        assert_eq!(submission.get_max_attempts(), 4);

        let circuit = submission.get_circuit().unwrap();
        assert_eq!(circuit.get_ir_version().unwrap(), "1.0");
        assert_eq!(circuit.get_num_qubits(), 2);
        assert_eq!(circuit.get_num_clbits(), 1);
        assert_eq!(circuit.get_operations().unwrap().len(), 0);

        let execution = submission.get_execution().unwrap();
        assert_eq!(execution.get_seed(), 99);
        assert!(matches!(
            execution.which().unwrap(),
            job_capnp::execution_request::Which::StateVector(())
        ));
        assert!(matches!(
            submission.get_backend_selection().unwrap().which().unwrap(),
            job_capnp::backend_selection::Which::Automatic(())
        ));
    }

    #[test]
    fn statevector_result_round_trips_complex_amplitudes() {
        let mut message = capnp::message::Builder::new_default();
        {
            let mut reply = message.init_root::<job_capnp::job_reply::Builder>();
            reply.set_protocol_version(1);

            let mut result = reply.reborrow().init_result();
            result.set_job_id("job-statevector");
            result.set_backend_id("cpu.statevector");
            result.set_elapsed_nanos(42);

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
        capnp::serialize::write_message(&mut bytes, &message).unwrap();
        let reader = capnp::serialize::read_message(
            &mut Cursor::new(bytes),
            capnp::message::ReaderOptions::new(),
        )
        .unwrap();
        let reply = reader.get_root::<job_capnp::job_reply::Reader>().unwrap();
        let result = match reply.which().unwrap() {
            job_capnp::job_reply::Which::Result(result) => result.unwrap(),
            _ => panic!("expected result reply"),
        };
        assert_eq!(result.get_job_id().unwrap(), "job-statevector");
        assert_eq!(result.get_backend_id().unwrap(), "cpu.statevector");
        assert_eq!(result.get_elapsed_nanos(), 42);

        let payload = match result.get_payload().unwrap().which().unwrap() {
            job_capnp::result_payload::Which::StateVector(state) => state.unwrap(),
            _ => panic!("expected state-vector payload"),
        };
        let amplitudes = payload.get_amplitudes().unwrap();
        assert_eq!(amplitudes.len(), 2);
        assert_eq!(amplitudes.get(0).get_real(), 1.0);
        assert_eq!(amplitudes.get(0).get_imaginary(), 0.0);
        assert_eq!(amplitudes.get(1).get_real(), 0.0);
        assert_eq!(amplitudes.get(1).get_imaginary(), 0.5);
    }

    #[test]
    fn trajectory_result_round_trips_measurement_metadata() {
        let mut message = capnp::message::Builder::new_default();
        {
            let mut reply = message.init_root::<job_capnp::job_reply::Builder>();
            reply.set_protocol_version(1);
            let mut result = reply.reborrow().init_result();
            result.set_job_id("job-trajectory");
            result.set_backend_id("cpu.trajectory");

            let mut trajectory = result.reborrow().init_payload().init_trajectory();
            let mut state = trajectory.reborrow().init_state(1);
            state.reborrow().get(0).set_real(0.0);
            state.reborrow().get(0).set_imaginary(1.0);

            let mut bits = trajectory.reborrow().init_classical_bits(2);
            bits.set(0, true);
            bits.set(1, false);

            let mut measurements = trajectory.reborrow().init_measurements(1);
            let mut measurement = measurements.reborrow().get(0);
            measurement.set_operation_index(7);
            measurement.set_qubit(2);
            measurement.set_target(1);
            measurement.set_value(true);
        }

        let mut bytes = Vec::new();
        capnp::serialize::write_message(&mut bytes, &message).unwrap();
        let reader = capnp::serialize::read_message(
            &mut Cursor::new(bytes),
            capnp::message::ReaderOptions::new(),
        )
        .unwrap();
        let reply = reader.get_root::<job_capnp::job_reply::Reader>().unwrap();
        let result = match reply.which().unwrap() {
            job_capnp::job_reply::Which::Result(result) => result.unwrap(),
            _ => panic!("expected result reply"),
        };
        let trajectory = match result.get_payload().unwrap().which().unwrap() {
            job_capnp::result_payload::Which::Trajectory(value) => value.unwrap(),
            _ => panic!("expected trajectory payload"),
        };

        assert_eq!(trajectory.get_state().unwrap().get(0).get_imaginary(), 1.0);
        let bits = trajectory.get_classical_bits().unwrap();
        assert_eq!(bits.len(), 2);
        assert!(bits.get(0));
        assert!(!bits.get(1));
        let measurement = trajectory.get_measurements().unwrap().get(0);
        assert_eq!(measurement.get_operation_index(), 7);
        assert_eq!(measurement.get_qubit(), 2);
        assert_eq!(measurement.get_target(), 1);
        assert!(measurement.get_value());
    }

    #[test]
    fn stabilizer_result_round_trips_diagnostic_generators() {
        let mut message = capnp::message::Builder::new_default();
        {
            let mut reply = message.init_root::<job_capnp::job_reply::Builder>();
            reply.set_protocol_version(1);
            let mut result = reply.reborrow().init_result();
            result.set_job_id("job-stabilizer");
            let mut stabilizer = result.reborrow().init_payload().init_stabilizer();

            let mut bits = stabilizer.reborrow().init_classical_bits(2);
            bits.set(0, false);
            bits.set(1, true);

            let mut generators = stabilizer.reborrow().init_stabilizer_generators(2);
            generators.set(0, "Z0");
            generators.set(1, "X1");
        }

        let mut bytes = Vec::new();
        capnp::serialize::write_message(&mut bytes, &message).unwrap();
        let reader = capnp::serialize::read_message(
            &mut Cursor::new(bytes),
            capnp::message::ReaderOptions::new(),
        )
        .unwrap();
        let reply = reader.get_root::<job_capnp::job_reply::Reader>().unwrap();
        let result = match reply.which().unwrap() {
            job_capnp::job_reply::Which::Result(result) => result.unwrap(),
            _ => panic!("expected result reply"),
        };
        let stabilizer = match result.get_payload().unwrap().which().unwrap() {
            job_capnp::result_payload::Which::Stabilizer(value) => value.unwrap(),
            _ => panic!("expected stabilizer payload"),
        };

        let bits = stabilizer.get_classical_bits().unwrap();
        assert_eq!(bits.len(), 2);
        assert!(!bits.get(0));
        assert!(bits.get(1));
        let generators = stabilizer.get_stabilizer_generators().unwrap();
        assert_eq!(generators.get(0).unwrap(), "Z0");
        assert_eq!(generators.get(1).unwrap(), "X1");
    }

    #[test]
    fn aggregated_shot_counts_round_trip() {
        let mut message = capnp::message::Builder::new_default();
        {
            let mut reply = message.init_root::<job_capnp::job_reply::Builder>();
            reply.set_protocol_version(1);
            let mut result = reply.reborrow().init_result();
            result.set_job_id("job-shots");

            let mut shots = result
                .reborrow()
                .init_payload()
                .init_shot_results()
                .init_results(1);
            let mut shot = shots.reborrow().get(0);
            let mut bits = shot.reborrow().init_classical_bits(2);
            bits.set(0, true);
            bits.set(1, false);

            let mut counts = result
                .reborrow()
                .init_payload()
                .init_shot_counts();
            counts.set_shots(5);
            let mut entries = counts.reborrow().init_counts(1);
            let mut entry = entries.reborrow().get(0);
            let mut count_bits = entry.reborrow().init_classical_bits(2);
            count_bits.set(0, true);
            count_bits.set(1, false);
            entry.set_count(5);
        }

        let mut bytes = Vec::new();
        capnp::serialize::write_message(&mut bytes, &message).unwrap();
        let reader = capnp::serialize::read_message(
            &mut Cursor::new(bytes),
            capnp::message::ReaderOptions::new(),
        )
        .unwrap();
        let reply = reader.get_root::<job_capnp::job_reply::Reader>().unwrap();
        let result = match reply.which().unwrap() {
            job_capnp::job_reply::Which::Result(result) => result.unwrap(),
            _ => panic!("expected result reply"),
        };
        let counts = match result.get_payload().unwrap().which().unwrap() {
            job_capnp::result_payload::Which::ShotCounts(value) => value.unwrap(),
            _ => panic!("expected aggregated shot-count payload"),
        };
        assert_eq!(counts.get_shots(), 5);
        let entry = counts.get_counts().unwrap().get(0);
        let bits = entry.get_classical_bits().unwrap();
        assert_eq!(bits.len(), 2);
        assert!(bits.get(0));
        assert!(!bits.get(1));
        assert_eq!(entry.get_count(), 5);
    }

    #[test]
    fn external_result_descriptor_round_trips_integrity_metadata() {
        let digest = [0x5a; 32];
        let mut message = capnp::message::Builder::new_default();
        {
            let mut reply = message.init_root::<job_capnp::job_reply::Builder>();
            reply.set_protocol_version(1);
            let mut result = reply.reborrow().init_result();
            result.set_job_id("job-external");
            let mut external = result.reborrow().init_payload().init_external();
            external.set_artifact_id("provider-artifact-01");
            external.set_byte_length(4096);
            external.set_sha256(&digest);
            external.set_codec_id("vendor.codec.v1");
        }

        let mut bytes = Vec::new();
        capnp::serialize::write_message(&mut bytes, &message).unwrap();
        let reader = capnp::serialize::read_message(
            &mut Cursor::new(bytes),
            capnp::message::ReaderOptions::new(),
        )
        .unwrap();
        let reply = reader.get_root::<job_capnp::job_reply::Reader>().unwrap();
        let result = match reply.which().unwrap() {
            job_capnp::job_reply::Which::Result(result) => result.unwrap(),
            _ => panic!("expected result reply"),
        };
        let external = match result.get_payload().unwrap().which().unwrap() {
            job_capnp::result_payload::Which::External(value) => value.unwrap(),
            _ => panic!("expected external payload"),
        };

        assert_eq!(external.get_artifact_id().unwrap(), "provider-artifact-01");
        assert_eq!(external.get_byte_length(), 4096);
        assert_eq!(external.get_sha256().unwrap(), digest);
        assert_eq!(external.get_codec_id().unwrap(), "vendor.codec.v1");
    }

    #[test]
    fn detailed_shot_results_preserve_order_and_register_bits() {
        let mut message = capnp::message::Builder::new_default();
        {
            let mut reply = message.init_root::<job_capnp::job_reply::Builder>();
            reply.set_protocol_version(1);
            let mut result = reply.reborrow().init_result();
            result.set_job_id("job-detailed-shots");

            let mut shots = result
                .reborrow()
                .init_payload()
                .init_shot_results()
                .init_results(2);

            let mut first = shots.reborrow().get(0);
            let mut first_bits = first.reborrow().init_classical_bits(2);
            first_bits.set(0, true);
            first_bits.set(1, false);

            let mut second = shots.reborrow().get(1);
            let mut second_bits = second.reborrow().init_classical_bits(2);
            second_bits.set(0, false);
            second_bits.set(1, true);
        }

        let mut bytes = Vec::new();
        capnp::serialize::write_message(&mut bytes, &message).unwrap();
        let reader = capnp::serialize::read_message(
            &mut Cursor::new(bytes),
            capnp::message::ReaderOptions::new(),
        )
        .unwrap();
        let reply = reader.get_root::<job_capnp::job_reply::Reader>().unwrap();
        let result = match reply.which().unwrap() {
            job_capnp::job_reply::Which::Result(result) => result.unwrap(),
            _ => panic!("expected result reply"),
        };
        let shots = match result.get_payload().unwrap().which().unwrap() {
            job_capnp::result_payload::Which::ShotResults(value) => value.unwrap(),
            _ => panic!("expected detailed shot-results payload"),
        };
        let results = shots.get_results().unwrap();
        assert_eq!(results.len(), 2);

        let first_bits = results.get(0).get_classical_bits().unwrap();
        assert!(first_bits.get(0));
        assert!(!first_bits.get(1));

        let second_bits = results.get(1).get_classical_bits().unwrap();
        assert!(!second_bits.get(0));
        assert!(second_bits.get(1));
    }

    #[test]
    fn capnp_message_survives_port_frame() {
        let mut message = capnp::message::Builder::new_default();
        {
            let mut request = message.init_root::<job_capnp::job_request::Builder>();
            request.set_protocol_version(1);
            request
                .reborrow()
                .init_query_result()
                .set_job_id("port-frame-round-trip");
        }

        let mut capnp_bytes = Vec::new();
        capnp::serialize::write_message(&mut capnp_bytes, &message).unwrap();

        let mut framed = Vec::new();
        transport::write_frame(&mut framed, &capnp_bytes).unwrap();
        let payload = transport::read_frame(&mut framed.as_slice())
            .unwrap()
            .expect("one framed message");

        let reader = capnp::serialize::read_message(
            &mut Cursor::new(payload),
            capnp::message::ReaderOptions::new(),
        )
        .unwrap();
        let request = reader.get_root::<job_capnp::job_request::Reader>().unwrap();
        assert_eq!(request.get_protocol_version(), 1);
        let control = match request.which().unwrap() {
            job_capnp::job_request::Which::QueryResult(control) => control.unwrap(),
            _ => panic!("expected queryResult request"),
        };
        assert_eq!(control.get_job_id().unwrap(), "port-frame-round-trip");
    }

    #[test]
    fn rejects_truncated_capnp_message() {
        let mut message = capnp::message::Builder::new_default();
        {
            let mut request = message.init_root::<job_capnp::job_request::Builder>();
            request.set_protocol_version(1);
            request
                .reborrow()
                .init_query_result()
                .set_job_id("truncated-message");
        }

        let mut bytes = Vec::new();
        capnp::serialize::write_message(&mut bytes, &message).unwrap();
        assert!(bytes.len() > 1);
        bytes.truncate(bytes.len() - 1);

        let result = capnp::serialize::read_message(
            &mut Cursor::new(bytes),
            capnp::message::ReaderOptions::new(),
        );
        assert!(result.is_err());
    }


    #[test]
    fn capnp_reader_enforces_traversal_limit() {
        let mut message = capnp::message::Builder::new_default();
        {
            let mut request = message.init_root::<job_capnp::job_request::Builder>();
            request.set_protocol_version(1);
            request
                .reborrow()
                .init_query_result()
                .set_job_id("bounded-reader");
        }

        let mut bytes = Vec::new();
        capnp::serialize::write_message(&mut bytes, &message).unwrap();

        let mut options = capnp::message::ReaderOptions::new();
        options.traversal_limit_in_words = Some(0);
        let result = capnp::serialize::read_message(&mut Cursor::new(bytes), options);

        assert!(
            result.is_err(),
            "a zero-word traversal budget must reject the root message"
        );
    }


    #[test]
    fn transport_request_id_round_trips_independently_of_job_id() {
        let mut request_message = capnp::message::Builder::new_default();
        {
            let mut request = request_message.init_root::<job_capnp::job_request::Builder>();
            request.set_protocol_version(1);
            request.set_request_id(0x1020_3040_5060_7080);
            request
                .reborrow()
                .init_query_result()
                .set_job_id("same-durable-job");
        }

        let mut request_bytes = Vec::new();
        capnp::serialize::write_message(&mut request_bytes, &request_message).unwrap();
        let request_reader = capnp::serialize::read_message(
            &mut Cursor::new(request_bytes),
            capnp::message::ReaderOptions::new(),
        )
        .unwrap();
        let request = request_reader
            .get_root::<job_capnp::job_request::Reader>()
            .unwrap();
        assert_eq!(request.get_request_id(), 0x1020_3040_5060_7080);
        let control = match request.which().unwrap() {
            job_capnp::job_request::Which::QueryResult(value) => value.unwrap(),
            _ => panic!("expected queryResult request"),
        };
        assert_eq!(control.get_job_id().unwrap(), "same-durable-job");

        let mut reply_message = capnp::message::Builder::new_default();
        {
            let mut reply = reply_message.init_root::<job_capnp::job_reply::Builder>();
            reply.set_protocol_version(1);
            reply.set_request_id(0x1020_3040_5060_7080);
            let mut accepted = reply.reborrow().init_accepted();
            accepted.set_job_id("same-durable-job");
            accepted.set_state(job_capnp::JobState::Queued);
        }

        let mut reply_bytes = Vec::new();
        capnp::serialize::write_message(&mut reply_bytes, &reply_message).unwrap();
        let reply_reader = capnp::serialize::read_message(
            &mut Cursor::new(reply_bytes),
            capnp::message::ReaderOptions::new(),
        )
        .unwrap();
        let reply = reply_reader
            .get_root::<job_capnp::job_reply::Reader>()
            .unwrap();
        assert_eq!(reply.get_request_id(), 0x1020_3040_5060_7080);
    }

}
