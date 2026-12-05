defmodule QOrchestrator.RuntimeSupervisor do
  use Supervisor

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    Supervisor.start_link(__MODULE__, opts, name: name)
  end

  @impl true
  def init(opts) do
    task_supervisor = Keyword.get(opts, :task_supervisor_name, QOrchestrator.TaskSupervisor)
    scheduler = Keyword.get(opts, :scheduler_name, QOrchestrator.Scheduler)
    store = Keyword.get(opts, :store, QOrchestrator.Store.Server)

    transport_opts = Keyword.get(opts, :transport, Application.get_env(:qorchestrator, :sidecar))

    children = [
      {Task.Supervisor, name: task_supervisor},
      {QOrchestrator.Scheduler,
       name: scheduler,
       store: store,
       task_supervisor: task_supervisor,
       executor:
         Keyword.get(
           opts,
           :executor,
           Application.get_env(:qorchestrator, :executor, QOrchestrator.Executor.Unconfigured)
         ),
       max_concurrency:
         Keyword.get(
           opts,
           :max_concurrency,
           Application.get_env(:qorchestrator, :max_concurrency, System.schedulers_online())
         ),
       max_queue_size:
         Keyword.get(
           opts,
           :max_queue_size,
           Application.get_env(:qorchestrator, :max_queue_size, 10_000)
         ),
       retry_base_ms:
         Keyword.get(
           opts,
           :retry_base_ms,
           Application.get_env(:qorchestrator, :retry_base_ms, 100)
         )}
    ]

    children =
      if transport_opts do
        children ++ [{QOrchestrator.Transport.Supervisor, transport_opts}]
      else
        children
      end

    Supervisor.init(children, strategy: :one_for_all, max_restarts: 10, max_seconds: 10)
  end
end
