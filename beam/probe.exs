{:ok, request} = :ecapnp.set_root(:"JobRequest", :job_capnp)
:ok = :ecapnp.set(:protocolVersion, 1, request)
:ok = :ecapnp.set({:queryResult, [{:jobId, "beam-probe-job"}]}, request)

encoded = :ecapnp_message.write(request)
{:ok, segments, <<>>} = :ecapnp_message.read(encoded)
{:ok, decoded} = :ecapnp.get_root(:"JobRequest", :job_capnp, segments)

1 = :ecapnp.get(:protocolVersion, decoded)
{:queryResult, control} = :ecapnp.get(decoded)
"beam-probe-job" = :ecapnp.get(:jobId, control)

IO.puts("BEAM Cap'n Proto JobRequest encode/decode passed")
