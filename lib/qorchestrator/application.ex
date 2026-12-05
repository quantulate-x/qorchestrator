defmodule QOrchestrator.Application do
  use Application

  @impl true
  def start(_type, _args) do
    data_dir = Application.get_env(:qorchestrator, :data_dir, "data")
    File.mkdir_p!(data_dir)

    children = [
      {QOrchestrator.Store,
       path: Path.join(data_dir, "jobs.dets"),
       table: QOrchestrator.Store.Table,
       name: QOrchestrator.Store.Server},
      QOrchestrator.RuntimeSupervisor
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: QOrchestrator.RootSupervisor)
  end
end
