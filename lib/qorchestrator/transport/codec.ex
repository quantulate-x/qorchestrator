defmodule QOrchestrator.Transport.Codec do
  @moduledoc """
  Codec boundary for the QOrchestrator sidecar Port.

  Production implementations must encode/decode the canonical Cap'n Proto
  schema. `decode_reply/1` must run `QOrchestrator.Transport.CapnpFrame.validate/2`
  before invoking a schema reader, then enforce pointer, traversal, nesting, and
  allocation limits. `encode_request/2` must emit exactly one valid standard
  Cap'n Proto message. The bundled ecapnp prototype is deliberately not used
  as a production codec.
  """

  @callback encode_request(request :: term(), request_id :: non_neg_integer()) ::
              {:ok, binary()} | {:error, term()}

  @callback decode_reply(binary()) ::
              {:ok, request_id :: non_neg_integer(), reply :: term()} | {:error, term()}
end
