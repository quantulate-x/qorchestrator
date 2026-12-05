defmodule QOrchestrator.Store do
  use GenServer

  alias QOrchestrator.Job

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name))
  end

  def put(server, %Job{} = job), do: GenServer.call(server, {:put, job})
  def get(server, id), do: GenServer.call(server, {:get, id})
  def all(server), do: GenServer.call(server, :all)

  @impl true
  def init(opts) do
    path = Keyword.fetch!(opts, :path)
    table = Keyword.get(opts, :table, __MODULE__.Table)
    File.mkdir_p!(Path.dirname(path))

    case :dets.open_file(table, file: String.to_charlist(path), type: :set, repair: true) do
      {:ok, ^table} -> {:ok, %{table: table}}
      {:error, reason} -> {:stop, {:dets_open_failed, reason}}
    end
  end

  @impl true
  def handle_call({:put, %Job{} = job}, _from, state) do
    reply =
      case :dets.insert(state.table, {job.id, job}) do
        :ok -> :dets.sync(state.table)
        error -> error
      end

    {:reply, reply, state}
  end

  def handle_call({:get, id}, _from, state) do
    reply =
      case :dets.lookup(state.table, id) do
        [{^id, job}] -> {:ok, job}
        [] -> {:error, :not_found}
      end

    {:reply, reply, state}
  end

  def handle_call(:all, _from, state) do
    jobs =
      :dets.foldl(fn {_id, job}, acc -> [job | acc] end, [], state.table)
      |> Enum.sort_by(&{&1.inserted_at, &1.id})

    {:reply, jobs, state}
  end

  @impl true
  def terminate(_reason, state) do
    :dets.sync(state.table)
    :dets.close(state.table)
  end
end
