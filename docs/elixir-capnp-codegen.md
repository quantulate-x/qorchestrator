# Elixir Cap'n Proto Code Generator

Status: Accepted; plugin bootstrap and initial Struct layout metadata generation implemented, production codec remains unqualified.

## Context

QOrchestrator uses Cap'n Proto as its cross-process protocol. The existing Rust side already has generated bindings and a bounded reader. The BEAM side currently has only a framing validator and a Port owner; the pinned `kaos/ecapnp` experiment is not a production dependency because its parser has not been qualified for bounded traversal, allocation, and malformed-input handling.

The Elixir side must not parse `.capnp` source itself, and it must not depend on runtime schema reflection for the hot path. Schema parsing and layout calculation belong to the official Cap'n Proto compiler.

## Decision

Implement a dedicated `capnpc-elixir` compiler plugin.

- The plugin consumes the official, standard (unpacked) `CodeGeneratorRequest` from stdin. It writes generated source files into the output directory supplied by `capnp compile` (the compiler runs the plugin with that directory as its working directory).
- The official compiler remains responsible for parsing schemas, resolving imports, assigning field layout, and constructing the request.
- Implement the plugin executable in Rust, using the `capnp` crate's bundled `schema_capnp` bindings to bootstrap decoding of `CodeGeneratorRequest`. It emits Elixir source; this does not move the QOrchestrator runtime into Rust.
- The plugin writes only its generated source files into the compiler-provided output directory. It does not use a Protobuf-style `CodeGeneratorResponse`. Diagnostics go to stderr; stdout is reserved for protocol/debug behavior defined by the Cap'n Proto tool, not generated file contents.
- Generate modules only for the files explicitly requested by the compiler. Imported schemas are available as dependencies for name/type resolution but are not emitted unless requested.
- Generated modules use compile-time-known type IDs, field ordinals, data/pointer offsets, discriminants, and type information. Accessors should be specialized for the schema rather than doing per-field name lookup or runtime schema interpretation.
- Keep the runtime in BEAM/Elixir. Generated code delegates primitive wire operations and pointer traversal to a small runtime API with explicit limits. The runtime must validate pointers, segment bounds, list element sizes, nesting depth, and traversal budget before materializing values.
- Keep the existing Rust sidecar and supervised Port boundary. Do not introduce a NIF, JSON, or Erlang External Term Format as a fallback.

## Generator implementation language

Rust is selected for the plugin executable only because the official Rust Cap'n Proto runtime already bundles generated bindings for the compiler's `schema.capnp`. This avoids a bootstrap parser and avoids implementing a second schema parser. The emitted binding code and the message runtime remain Elixir/BEAM code.

## Generated API direction

The initial API should expose schema-specific modules and predictable functions for:
- struct readers and builders;
- primitive scalar fields;
- enums and union discriminants;
- pointer fields (Text, Data, Struct, List);
- nested structs and lists.

The generated representation should avoid copying large Data/Text/list payloads when a safe sub-binary or view can be retained. Conversion to ordinary Elixir values should be explicit, because copying and term allocation are observable costs on the BEAM.

Unsupported schema constructs must fail code generation with a useful error. The plugin must never silently emit a partial or wire-incompatible binding.

## Compatibility and safety requirements

- Wire compatibility is defined by the official Cap'n Proto encoding and the canonical QCI/QOrchestrator schemas, not by a private encoding.
- Preserve field ordinals and type IDs exactly; generated code must not infer layout from source declaration order.
- Reject malformed or unsupported compiler requests cleanly.
- Bound plugin input size and use Cap'n Proto reader traversal/nesting limits.
- Runtime message parsing must enforce the existing 64 MiB frame cap before schema decoding, plus explicit traversal, nesting, and collection limits.
- Generated code is not a substitute for runtime validation: all offsets and pointers still refer to untrusted message bytes.
- No production integration until Rust↔BEAM round-trip coverage exists for every supported primitive, pointer, list, enum, and union shape, plus malformed-input and resource-limit tests.

## Delivery stages

1. **Plugin bootstrap:** completed. The Rust executable decodes compiler requests and writes deterministic Elixir files through `capnp compile`.
2. **Schema metadata generation:** file/type identities and initial Struct layout metadata are implemented and compiled in CI. Generated Struct metadata includes data/pointer word counts, discriminant layout, field code order/discriminants, Slot offsets, and Slot type tags. Enum enumerants and nested-scope type discovery are also implemented. Referenced type IDs and default values remain to be generated and tested.
3. **BEAM runtime:** implement bounded primitive and pointer readers/writers, with adversarial input tests.
4. **Generated accessors:** add specialized readers/builders and Rust↔BEAM conformance fixtures.
5. **Performance qualification:** benchmark encode/decode throughput, latency, allocations, and retained binary memory against the current prototype and Rust implementation. Do not claim a speedup before measurement.
6. **Integration:** implement the production `QOrchestrator.Transport.Codec` only after the above gates pass.

## References

- https://capnproto.org/otherlang — official compiler plugin protocol and guidance not to write a schema parser.
- https://capnproto.org/encoding — canonical wire format and validation requirements.
- https://docs.rs/capnp/latest/capnp/schema_capnp/ — Rust runtime's generated compiler schema bindings.
