# Protocol schemas

- `job.capnp` defines QOrchestrator job submission, cancellation, status, and rejection messages.
- `job.capnp` imports the canonical QCI 1.0 schema from `quantulate-x/qci/schemas/qci.capnp`.
- `qci.commit` pins the exact upstream revision used for schema compilation and review.

The protocol carries QCI circuit semantics, the exact QSim execution mode/seed, and QPlanner's Auto/Explicit backend selection. Shot counts use UInt64 on the wire and must be range-checked before conversion to Rust `usize`. Backend IDs remain namespaced strings and are validated by QSim/QPlanner.

The schema is not yet a runtime integration. Generated Erlang/Elixir and Rust bindings, cross-language fixtures, and the actual port/transport adapter remain separate work. The Elixir scheduler currently stores local Erlang terms; do not describe that path as Cap'n Proto transport.
