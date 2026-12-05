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
