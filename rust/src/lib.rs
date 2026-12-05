//! Generated Cap'n Proto bindings for the QOrchestrator/QCI wire schemas.
//!
//! The QCI schema is vendored from the exact revision in `../schemas/qci.commit`.
//! Keep this crate limited to wire types; execution adapters belong in a separate layer.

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
        assert_eq!(
            request.get_query_result().unwrap().get_job_id().unwrap(),
            "job-round-trip"
        );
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
            amplitudes.get(0).set_real(1.0);
            amplitudes.get(0).set_imaginary(0.0);
            amplitudes.get(1).set_real(0.0);
            amplitudes.get(1).set_imaginary(0.5);
        }

        let mut bytes = Vec::new();
        capnp::serialize::write_message(&mut bytes, &message).unwrap();
        let reader = capnp::serialize::read_message(
            &mut Cursor::new(bytes),
            capnp::message::ReaderOptions::new(),
        )
        .unwrap();
        let reply = reader.get_root::<job_capnp::job_reply::Reader>().unwrap();
        let result = reply.get_result().unwrap();
        assert_eq!(result.get_job_id().unwrap(), "job-statevector");
        assert_eq!(result.get_backend_id().unwrap(), "cpu.statevector");
        assert_eq!(result.get_elapsed_nanos(), 42);

        let amplitudes = result
            .get_payload()
            .unwrap()
            .get_state_vector()
            .unwrap()
            .get_amplitudes()
            .unwrap();
        assert_eq!(amplitudes.len(), 2);
        assert_eq!(amplitudes.get(0).get_real(), 1.0);
        assert_eq!(amplitudes.get(0).get_imaginary(), 0.0);
        assert_eq!(amplitudes.get(1).get_real(), 0.0);
        assert_eq!(amplitudes.get(1).get_imaginary(), 0.5);
    }
}
