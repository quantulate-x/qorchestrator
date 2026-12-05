[rust_fixture_path, beam_fixture_path] = System.argv()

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
IO.puts("BEAM decoded Rust fixture and wrote a Rust-readable Cap'n Proto request")
