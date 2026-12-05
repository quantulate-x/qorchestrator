defmodule QOrchestrator.Scheduler do
  use GenServer

  alias QOrchestrator.Job
  alias QOrchestrator.Store

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name))
  end

  def submit(server, %Job{} = job), do: GenServer.call(server, {:submit, job})
  def cancel(server, id), do: GenServer.call(server, {:cancel, id})
  def get(server, id), do: GenServer.call(server, {:get, id})
  def stats(server), do: GenServer.call(server, :stats)

  @impl true
  def init(opts) do
    store = Keyword.fetch!(opts, :store)
    task_supervisor = Keyword.fetch!(opts, :task_supervisor)
    max_concurrency = Keyword.get(opts, :max_concurrency, System.schedulers_online())
    max_queue_size = Keyword.get(opts, :max_queue_size, 10_000)
    executor = Keyword.get(opts, :executor, QOrchestrator.Executor.Unconfigured)
    retry_base_ms = Keyword.get(opts, :retry_base_ms, 100)

    unless is_integer(max_concurrency) and max_concurrency > 0 do
      raise ArgumentError, "max_concurrency must be a positive integer"
    end

    unless is_integer(max_queue_size) and max_queue_size > 0 do
      raise ArgumentError, "max_queue_size must be a positive integer"
    end

    unless is_integer(retry_base_ms) and retry_base_ms >= 0 do
      raise ArgumentError, "retry_base_ms must be a non-negative integer"
    end

    jobs = Store.all(store)

    Enum.each(jobs, fn
      %Job{status: status} = job when status in [:running, :retry_wait] ->
        recovered_job = Job.transition(job, :queued)
        :ok = Store.put(store, recovered_job)

      _job ->
        :ok
    end)

    state = %{
      store: store,
      task_supervisor: task_supervisor,
      executor: executor,
      max_concurrency: max_concurrency,
      max_queue_size: max_queue_size,
      retry_base_ms: retry_base_ms,
      queue: :queue.new(),
      active: %{}
    }

    {:ok, dispatch(state)}
  end

  @impl true
  def handle_call({:submit, %Job{} = job}, _from, state) do
    case Store.get(state.store, job.id) do
      {:ok, _existing} ->
        {:reply, {:error, :already_exists}, state}

      {:error, :not_found} ->
        if :queue.len(state.queue) >= state.max_queue_size do
          {:reply, {:error, :queue_full}, state}
        else
          queued = Job.transition(job, :queued)

          case Store.put(state.store, queued) do
            :ok ->
              {:reply, {:ok, queued}, dispatch(state)}

            error ->
              {:reply, error, state}
          end
        end
    end
  end

  def handle_call({:cancel, id}, _from, state) do
    case Store.get(state.store, id) do
      {:ok, %Job{status: status}} when status in [:completed, :failed, :cancelled] ->
        {:reply, {:error, :terminal_job}, state}

      {:ok, job} ->
        active =
          Enum.reduce(state.active, state.active, fn {ref, entry}, acc ->
            if entry.job.id == id do
              Task.shutdown(entry.task, :brutal_kill)
              Process.demonitor(ref, [:flush])
              Map.delete(acc, ref)
            else
              acc
            end
          end)

        cancelled = Job.transition(job, :cancelled)
        :ok = Store.put(state.store, cancelled)
        next_state = %{state | active: active, queue: remove_queued(state.queue, id)}
        {:reply, {:ok, cancelled}, dispatch(next_state)}

      {:error, :not_found} ->
        {:reply, {:error, :not_found}, state}
    end
  end

  def handle_call({:get, id}, _from, state) do
    {:reply, Store.get(state.store, id), state}
  end

  def handle_call(:stats, _from, state) do
    {:reply,
     %{
       queued: :queue.len(state.queue),
       active: map_size(state.active),
       max_concurrency: state.max_concurrency,
       max_queue_size: state.max_queue_size
     }, state}
  end

  @impl true
  def handle_info({ref, result}, state) when is_map_key(state.active, ref) do
    Process.demonitor(ref, [:flush])
    entry = Map.fetch!(state.active, ref)
    next = complete(entry.job, result, state)
    {:noreply, %{next | active: Map.delete(next.active, ref)} |> dispatch()}
  end

  def handle_info({ref, _late_result}, state) when is_reference(ref) do
    {:noreply, state}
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
        {:noreply, dispatch(state)}

      _ ->
        {:noreply, state}
    end
  end

  defp dispatch(state) do
    state = refill_queue(state)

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
                  apply(state.executor, :run, [running.id, running.payload, running.attempt])
                end)

              active = Map.put(state.active, task.ref, %{job: running, task: task})
              dispatch(%{state | active: active})

            _ ->
              dispatch(state)
          end
      end
    end
  end

  defp refill_queue(state) do
    available = state.max_queue_size - :queue.len(state.queue)

    if available <= 0 do
      state
    else
      reserved =
        state.queue
        |> :queue.to_list()
        |> Kernel.++(Enum.map(state.active, fn {_ref, entry} -> entry.job.id end))
        |> MapSet.new()

      pending_ids =
        state.store
        |> Store.all()
        |> Enum.filter(fn
          %Job{status: :queued, id: id} -> not MapSet.member?(reserved, id)
          _job -> false
        end)
        |> Enum.take(available)
        |> Enum.map(& &1.id)

      %{state | queue: :queue.join(state.queue, :queue.from_list(pending_ids))}
    end
  end

  defp complete(job, {:ok, result}, state) do
    completed = Job.transition(job, :completed, result: result, error: nil)
    :ok = Store.put(state.store, completed)
    state
  end

  defp complete(job, {:error, reason}, state), do: retry_or_fail(job, reason, state)

  defp complete(job, other, state),
    do: retry_or_fail(job, {:invalid_executor_result, other}, state)

  defp retry_or_fail(job, reason, state) do
    if job.attempt < job.max_attempts do
      retrying = Job.transition(job, :retry_wait, error: reason)
      :ok = Store.put(state.store, retrying)
      exponent = min(job.attempt - 1, 16)
      delay = min(state.retry_base_ms * trunc(:math.pow(2, exponent)), 60_000)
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
