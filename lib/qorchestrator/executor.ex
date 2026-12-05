defmodule QOrchestrator.Executor do
  @moduledoc """
  Behaviour implemented by the adapter that invokes QPlanner/QSim or a remote worker.
  Implementations must be safe to call concurrently and should make external effects
  idempotent using the job ID and attempt number.
  """

  @callback run(job_id :: String.t(), payload :: term(), attempt :: pos_integer()) ::
              {:ok, term()} | {:error, term()}
end

defmodule QOrchestrator.Executor.Unconfigured do
  @behaviour QOrchestrator.Executor

  @impl true
  def run(_job_id, _payload, _attempt), do: {:error, :executor_not_configured}
end
