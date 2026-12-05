defmodule QOrchestrator.Scheduler do
  use GenServer

  alias QOrchestrator.Job
  alias QOrchestrator.Store

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name))
  end

  def submit(server, %Job{} = job), do: GenServer.call(server, {:submit, job})
  def cancel(server, id), do: GenServer.call(server, {:cancel, id})
  def get(server, id), do: Store.get(Keyword.fetch!(server_opts(server), :store), id)
  def stats(server), do: GenServer.call(server, :stats)

  defp server_opts(server) when is_pid(server), do: GenServer.call(server, :configuration)
  defp server_opts(server), do: GenServer.call(server, :configuration)

  @impl true
  def init(opts) do
    store = Keyword.fetch!(opts, :store)
    task_supervisor = Keyword.fetch!(opts, :task_supervisor)
    max_concurrency = Keyword.get(opts, :max_concurrency, System.schedulers_online())
    executor = Keyword.get(opts, :executor, QOrchestrator.Executor.Unconfigured)
    retry_base_ms = Keyword.get(opts, :retry_base_ms, 100)

    unless is_integer(max_concurrency) and max_concurrency > 0 do
      raise ArgumentError, "max_concurrency must be a positive integer"
    end

    jobs = Store.all(store)

    recovered =
      Enum.map(jobs, fn
        %Job{status: status} = job when status in [:running, :retry_wait] ->
          recovered_job = Job.transition(job, :queued)
          :ok = Store.put(store, recovered_job)
          recovered_job

        job ->
          job
      end)

    queue =
      recovered
      |> Enum.filter(&(&1.status == :queued))
      |> :queue.from_list()

    {:ok,
     %{
       store: store,
       task_supervisor: task_supervisor,
       executor: executor,
       max_concurrency: max_concurrency,
       retry_base_ms: retry_base_ms,
       queue: queue,
       active: %{}
     }}
    |> dispatch()
  end

  @impl true
  def handle_call({:submit, %Job{} = job}, _from, state) do
    case Store.get(state.store, job.id) do
      {:ok, _existing} ->
        {:reply, {:error, :already_exists}, state}

      {:error, :not_found} ->
        queued = Job.transition(job, :queued)

        case Store.put(state.store, queued) do
          :ok ->
            {:reply, {:ok, queued}, %{state | queue: :queue.in(queued.id, state.queue)} |> dispatch()}

          error ->
            {:reply, error, state}
        end
    end
  end

  def handle_call({:cancel, id}, _from, state) do
    case Store.get(state.store, id) do
      {:ok, %Job{status: status} = job} when status in [:completed, :failed, :cancelled] ->
        {:reply, {:error, :terminal_job}, state}

      {:ok, job} ->
        {active, result} =
          Enum.reduce(state.active, {state.active, :not_running}, fn {ref, entry},
                                                                    {acc, found} ->
            if entry.job.id == id do
              Task.shutdown(entry.task, :brutal_kill)
              Process.demonitor(ref, [:flush])
              {Map.delete(acc, ref), :running}
            else
              {acc, found}
            end
          end)

        cancelled = Job.transition(job, :cancelled)
        :ok = Store.put(state.store, cancelled)
        {:reply, {:ok, cancelled}, %{state | active: active, queue: remove_queued(state.queue, id)} |> dispatch()}
        |> case do
          {reply, next_state} -> {reply, next_state}
        end

      {:error, :not_found} ->
        {:reply, {:error, :not_found}, state}
    end
  end

  def handle_call(:stats, _from, state) do
    {:reply,
     %{
       queued: :queue.len(state.queue),
       active: map_size(state.active),
       max_concurrency: state.max_concurrency
     }, state}
  end

  def handle_call(:configuration, _from, state) do
    {:reply, [store: state.store], state}
  end

  @impl true
  def handle_info({ref, result}, state) when is_map_key(state.active, ref) do
    Process.demonitor(ref, [:flush])
    entry = Map.fetch!(state.active, ref)
    next = complete(entry.job, result, state)
    {:noreply, %{next | active: Map.delete(next.active, ref)} |> dispatch()}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, state) do
    case Map.pop(state.active, ref) do
      {nil, _active} ->
        {:noreply, state}

      {entry, active} ->
        next = retry_or_fail(entry.job, {:worker_down, reason}, %{state | active: active})
        {:noreply, dispatch(next)}
    end
  end

  def handle_info({:retry_ready, id}, state) do
    case Store.get(state.store, id) do
      {:ok, %Job{status: :retry_wait} = job} ->
        queued = Job.transition(job, :queued)
        :ok = Store.put(state.store, queued)
        {:noreply, %{state | queue: :queue.in(id, state.queue)} |> dispatch()}

      _ ->
        {:noreply, state}
    end
  end

  defp dispatch(state) do
    if map_size(state.active) >= state.max_concurrency do
      state
    else
      case :queue.out(state.queue) do
        {:empty, _queue} ->
          state

        {{:value, id}, queue} ->
          state = %{state | queue: queue}

          case Store.get(state.store, id) do
            {:ok, %Job{status: :queued} = job} ->
              running = Job.transition(job, :running, attempt: job.attempt + 1)
              :ok = Store.put(state.store, running)

              task =
                Task.Supervisor.async_nolink(state.task_supervisor, fn ->
                  state.executor.run(running.payload, running.attempt)
                end)

              active = Map.put(state.active, task.ref, %{job: running, task: task})
              dispatch(%{state | active: active})

            _ ->
              dispatch(state)
          end
      end
    end
  end

  defp complete(job, {:ok, result}, state) do
    completed = Job.transition(job, :completed, result: result, error: nil)
    :ok = Store.put(state.store, completed)
    state
  end

  defp complete(job, {:error, reason}, state), do: retry_or_fail(job, reason, state)
  defp complete(job, other, state), do: retry_or_fail(job, {:invalid_executor_result, other}, state)

  defp retry_or_fail(job, reason, state) do
    if job.attempt < job.max_attempts do
      retrying = Job.transition(job, :retry_wait, error: reason)
      :ok = Store.put(state.store, retrying)
      delay = state.retry_base_ms * trunc(:math.pow(2, job.attempt - 1))
      Process.send_after(self(), {:retry_ready, job.id}, delay)
      state
    else
      failed = Job.transition(job, :failed, error: reason)
      :ok = Store.put(state.store, failed)
      state
    end
  end

  defp remove_queued(queue, id) do
    queue
    |> :queue.to_list()
    |> Enum.reject(&(&1 == id))
    |> :queue.from_list()
  end
end
