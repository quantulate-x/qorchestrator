defmodule QOrchestrator.Job do
  @enforce_keys [:id, :payload]
  defstruct [
    :id,
    :payload,
    :result,
    :error,
    status: :queued,
    attempt: 0,
    max_attempts: 3,
    inserted_at: nil,
    updated_at: nil
  ]

  @type status :: :queued | :running | :retry_wait | :completed | :failed | :cancelled
  @type t :: %__MODULE__{}

  def new(id, payload, opts \\ [])

  def new(id, payload, opts) when is_binary(id) and byte_size(id) > 0 do
    now = System.system_time(:millisecond)
    max_attempts = Keyword.get(opts, :max_attempts, 3)

    if is_integer(max_attempts) and max_attempts > 0 do
      {:ok,
       %__MODULE__{
         id: id,
         payload: payload,
         max_attempts: max_attempts,
         inserted_at: now,
         updated_at: now
       }}
    else
      {:error, :invalid_max_attempts}
    end
  end

  def new(_, _, _), do: {:error, :invalid_job_id}

  def transition(%__MODULE__{} = job, status, attrs \\ []) do
    job
    |> struct(attrs)
    |> Map.put(:status, status)
    |> Map.put(:updated_at, System.system_time(:millisecond))
  end
end
