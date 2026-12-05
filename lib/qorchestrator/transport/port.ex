defmodule QOrchestrator.Transport.Port do
  @moduledoc """
  Supervised owner for one Rust sidecar OS process.

  The owner implements four-byte big-endian framing itself so it can reject
  an oversized frame before buffering its complete body. It serializes writes,
  correlates replies by requestId, enforces per-request deadlines, ignores
  late replies, and fails all in-flight calls when the sidecar exits.

  A production Cap'n Proto codec is intentionally not bundled yet. Inject a
  vetted implementation of QOrchestrator.Transport.Codec before enabling this
  process in production.
  """

  use GenServer
  require Logger

  @max_frame_bytes 64 * 1024 * 1024
  @max_request_id 0xFFFF_FFFF_FFFF_FFFF

  defstruct [:port, :codec, :next_request_id, pending: %{}, buffer: <<>>]

  def start_link(opts) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @doc """
  Sends one logical request and waits for its correlated reply.

  timeout is the request deadline in milliseconds. The caller-side GenServer
  timeout includes a small margin so the owner can return its typed timeout.
  """
  def request(server \\ __MODULE__, request, timeout \\ 5_000)
      when is_integer(timeout) and timeout > 0 do
    GenServer.call(server, {:request, request, timeout}, timeout + 1_000)
  end

  @impl true
  def init(opts) do
    executable = Keyword.fetch!(opts, :executable)
    codec = Keyword.fetch!(opts, :codec)
    args = Keyword.get(opts, :args, [])

    unless Code.ensure_loaded?(codec) and function_exported?(codec, :encode_request, 2) and
             function_exported?(codec, :decode_reply, 1) do
      raise ArgumentError, "codec must implement QOrchestrator.Transport.Codec"
    end

    port =
      Port.open({:spawn_executable, executable}, [
        :binary,
        :use_stdio,
        :exit_status,
        {:args, args}
      ])

    {:ok, %__MODULE__{port: port, codec: codec, next_request_id: 1}}
  end

  @impl true
  def handle_call({:request, request, timeout}, from, state) do
    {request_id, next_id} = allocate_request_id(state.next_request_id, state.pending)

    case state.codec.encode_request(request, request_id) do
      {:ok, payload}
      when is_binary(payload) and byte_size(payload) > 0 and
             byte_size(payload) <= @max_frame_bytes ->
        frame = <<byte_size(payload)::unsigned-big-32, payload::binary>>

        case Port.command(state.port, frame) do
          true ->
            timer = Process.send_after(self(), {:request_timeout, request_id}, timeout)
            pending = Map.put(state.pending, request_id, %{from: from, timer: timer})
            {:noreply, %{state | pending: pending, next_request_id: next_id}}

          false ->
            {:reply, {:error, :port_unavailable}, %{state | next_request_id: next_id}}
        end

      {:ok, payload} when is_binary(payload) ->
        {:reply, {:error, :invalid_frame_size}, %{state | next_request_id: next_id}}

      {:error, reason} ->
        {:reply, {:error, {:encode_failed, reason}}, %{state | next_request_id: next_id}}

      other ->
        {:reply, {:error, {:invalid_codec_response, other}}, %{state | next_request_id: next_id}}
    end
  end

  @impl true
  def handle_info({port, {:data, data}}, %{port: port} = state) do
    case consume_frames(state.buffer <> data, %{state | buffer: <<>>}) do
      {:ok, next_state} ->
        {:noreply, next_state}

      {:error, reason, next_state} ->
        fail_pending(next_state.pending, {:error, {:protocol_error, reason}})
        {:stop, {:protocol_error, reason}, %{next_state | pending: %{}}}
    end
  end

  def handle_info({:request_timeout, request_id}, state) do
    case Map.pop(state.pending, request_id) do
      {nil, _pending} ->
        {:noreply, state}

      {%{from: from}, pending} ->
        GenServer.reply(from, {:error, :timeout})
        {:noreply, %{state | pending: pending}}
    end
  end

  def handle_info({port, {:exit_status, status}}, %{port: port} = state) do
    fail_pending(state.pending, {:error, {:sidecar_exit, status}})
    {:stop, {:sidecar_exit, status}, %{state | pending: %{}}}
  end

  @impl true
  def terminate(_reason, state) do
    fail_pending(state.pending, {:error, :transport_stopped})

    if is_port(state.port) and Port.info(state.port) != nil do
      Port.close(state.port)
    end

    :ok
  end

  defp consume_frames(buffer, state) when byte_size(buffer) < 4 do
    {:ok, %{state | buffer: buffer}}
  end

  defp consume_frames(<<length::unsigned-big-32, rest::binary>> = buffer, state) do
    cond do
      length == 0 ->
        {:error, :empty_frame, state}

      length > @max_frame_bytes ->
        {:error, :frame_too_large, state}

      byte_size(rest) < length ->
        {:ok, %{state | buffer: buffer}}

      true ->
        <<payload::binary-size(length), remaining::binary>> = rest

        case dispatch_reply(payload, state) do
          {:ok, next_state} -> consume_frames(remaining, next_state)
          {:error, reason, next_state} -> {:error, reason, next_state}
        end
    end
  end

  defp dispatch_reply(payload, state) do
    case state.codec.decode_reply(payload) do
      {:ok, request_id, reply} when is_integer(request_id) and request_id >= 0 ->
        case Map.pop(state.pending, request_id) do
          {nil, _pending} ->
            Logger.debug("discarding late or unknown sidecar reply requestId=#{request_id}")
            {:ok, state}

          {%{from: from, timer: timer}, pending} ->
            Process.cancel_timer(timer)
            GenServer.reply(from, {:ok, reply})
            {:ok, %{state | pending: pending}}
        end

      {:error, reason} ->
        {:error, {:codec_error, reason}, state}

      other ->
        {:error, {:invalid_codec_response, other}, state}
    end
  end

  defp allocate_request_id(candidate, pending) when candidate <= @max_request_id do
    if Map.has_key?(pending, candidate) do
      allocate_request_id(candidate + 1, pending)
    else
      {candidate, if(candidate == @max_request_id, do: 1, else: candidate + 1)}
    end
  end

  defp allocate_request_id(_candidate, pending), do: allocate_request_id(1, pending)

  defp fail_pending(pending, reply) do
    Enum.each(pending, fn {_request_id, %{from: from, timer: timer}} ->
      Process.cancel_timer(timer)
      GenServer.reply(from, reply)
    end)
  end
end

# End of QOrchestrator.Transport.Port
