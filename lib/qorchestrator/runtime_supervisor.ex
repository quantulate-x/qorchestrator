defmodule QOrchestrator.RuntimeSupervisor do
  use Supervisor

  def start_link(opts \\ []) do
    Supervisor.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    children = [
      {Task.Supervisor, name: QOrchestrator.TaskSupervisor},
      {QOrchestrator.Scheduler,
       name: QOrchestrator.Scheduler,
       store: QOrchestrator.Store.Server,
       task_supervisor: QOrchestrator.TaskSupervisor,
       executor:
         Application.get_env(:qorchestrator, :executor, QOrchestrator.Executor.Unconfigured),
       max_concurrency:
         Application.get_env(:qorchestrator, :max_concurrency, System.schedulers_online()),
       max_queue_size: Application.get_env(:qorchestrator, :max_queue_size, 10_000),
       retry_base_ms: Application.get_env(:qorchestrator, :retry_base_ms, 100)}
    ]

    Supervisor.init(children, strategy: :one_for_all, max_restarts: 10, max_seconds: 10)
  end
end
