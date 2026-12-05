defmodule QOrchestrator.Transport.Codec do
  @moduledoc """
  Codec boundary for the QOrchestrator sidecar Port.

  Production implementations must encode/decode the canonical Cap'n Proto
  schema and enforce parser traversal/allocation limits. The bundled
  ecapnp prototype is deliberately not used as a production codec.
  """

  @callback encode_request(request :: term(), request_id :: non_neg_integer()) ::
              {:ok, binary()} | {:error, term()}

  @callback decode_reply(binary()) ::
              {:ok, request_id :: non_neg_integer(), reply :: term()} | {:error, term()}
end
