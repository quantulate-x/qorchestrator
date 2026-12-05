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
       store: QOrchestrator.Store.Table,
       task_supervisor: QOrchestrator.TaskSupervisor}
    ]

    Supervisor.init(children, strategy: :one_for_all, max_restarts: 10, max_seconds: 10)
  end
end
