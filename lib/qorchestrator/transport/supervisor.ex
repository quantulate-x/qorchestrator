defmodule QOrchestrator.Transport.Supervisor do
  @moduledoc """
  Supervises and restarts the Rust sidecar Port owner independently.
  """

  use Supervisor

  def start_link(opts) do
    name = Keyword.get(opts, :name, __MODULE__)
    Supervisor.start_link(__MODULE__, opts, name: name)
  end

  @impl true
  def init(opts) do
    port_name = Keyword.get(opts, :port_name, QOrchestrator.Transport.Port)
    port_opts = opts |> Keyword.drop([:name, :port_name]) |> Keyword.put(:name, port_name)

    Supervisor.init(
      [{QOrchestrator.Transport.Port, port_opts}],
      strategy: :one_for_one,
      max_restarts: 10,
      max_seconds: 10
    )
  end
end
