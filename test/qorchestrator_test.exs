defmodule QOrchestrator.TestExecutor do
  @behaviour QOrchestrator.Executor

  @impl true
  def run(_job_id, %{action: :crash}, _attempt), do: exit(:simulated_worker_crash)
  def run(_job_id, %{action: :retry_once}, 1), do: {:error, :temporary}

  def run(_job_id, %{action: :sleep, milliseconds: ms}, _attempt) do
    Process.sleep(ms)
    {:ok, :finished}
  end

  def run(_job_id, payload, _attempt), do: {:ok, payload}
end

defmodule QOrchestratorTest do
  use ExUnit.Case, async: false

  alias QOrchestrator.{Job, Scheduler, Store}

  setup do
    suffix = System.unique_integer([:positive])
    table = String.to_atom("qorch_store_#{suffix}")
    path = Path.join(System.tmp_dir!(), "qorch-#{suffix}.dets")
    store_name = String.to_atom("qorch_store_server_#{suffix}")
    start_supervised!({Store, path: path, table: table, name: store_name})

    task_name = String.to_atom("qorch_tasks_#{suffix}")
    start_supervised!({Task.Supervisor, name: task_name})

    start_supervised!(
      {Scheduler,
       name: String.to_atom("qorch_scheduler_#{suffix}"),
       store: store_name,
       task_supervisor: task_name,
       executor: QOrchestrator.TestExecutor,
       max_concurrency: 2,
       retry_base_ms: 1}
    )

    {:ok,
     scheduler: String.to_atom("qorch_scheduler_#{suffix}"),
     store: store_name,
     task_supervisor: task_name,
     path: path}
  end

  test "limits active work to configured concurrency", %{scheduler: scheduler} do
    for id <- 1..6 do
      {:ok, job} = Job.new("job-#{id}", %{action: :sleep, milliseconds: 150})
      assert {:ok, _} = Scheduler.submit(scheduler, job)
    end

    assert eventually(fn ->
             %{active: 2, queued: 4} = Scheduler.stats(scheduler)
           end)
  end

  test "retries a failed attempt and completes the job", %{scheduler: scheduler} do
    {:ok, job} = Job.new("retry", %{action: :retry_once}, max_attempts: 2)
    assert {:ok, _} = Scheduler.submit(scheduler, job)

    assert eventually(fn ->
             {:ok, stored} = Scheduler.get(scheduler, "retry")
             stored.status == :completed and stored.attempt == 2
           end)
  end

  test "isolates a crashed worker and continues processing", %{scheduler: scheduler} do
    {:ok, crash} = Job.new("crash", %{action: :crash}, max_attempts: 1)
    {:ok, next} = Job.new("next", %{value: 42}, max_attempts: 1)
    assert {:ok, _} = Scheduler.submit(scheduler, crash)
    assert {:ok, _} = Scheduler.submit(scheduler, next)

    assert eventually(fn ->
             {:ok, failed} = Scheduler.get(scheduler, "crash")
             {:ok, completed} = Scheduler.get(scheduler, "next")
             failed.status == :failed and completed.status == :completed
           end)
  end

  test "cancels a running job", %{scheduler: scheduler} do
    {:ok, job} = Job.new("cancel", %{action: :sleep, milliseconds: 5_000})
    assert {:ok, _} = Scheduler.submit(scheduler, job)
    assert eventually(fn -> Scheduler.stats(scheduler).active == 1 end)
    assert {:ok, cancelled} = Scheduler.cancel(scheduler, "cancel")
    assert cancelled.status == :cancelled
  end

  test "recovers an interrupted running job from persisted state" do
    suffix = System.unique_integer([:positive])
    table = String.to_atom("qorch_recovery_store_#{suffix}")
    store = String.to_atom("qorch_recovery_server_#{suffix}")
    task_supervisor = String.to_atom("qorch_recovery_tasks_#{suffix}")
    scheduler = String.to_atom("qorch_recovery_scheduler_#{suffix}")
    path = Path.join(System.tmp_dir!(), "qorch-recovery-#{suffix}.dets")

    start_supervised!({Store, path: path, table: table, name: store})
    start_supervised!({Task.Supervisor, name: task_supervisor})

    {:ok, job} = Job.new("recover", %{value: :recovered}, max_attempts: 2)
    interrupted = Job.transition(job, :running, attempt: 1)
    assert :ok = Store.put(store, interrupted)

    start_supervised!(
      {Scheduler,
       name: scheduler,
       store: store,
       task_supervisor: task_supervisor,
       executor: QOrchestrator.TestExecutor,
       max_concurrency: 2,
       retry_base_ms: 1}
    )

    assert eventually(fn ->
             {:ok, recovered} = Scheduler.get(scheduler, "recover")
             recovered.status == :completed and recovered.attempt == 2
           end)
  end

  test "persists job state in DETS", %{store: store, path: path} do
    {:ok, job} = Job.new("durable", %{answer: 42})
    assert :ok = Store.put(store, job)
    assert {:ok, ^job} = Store.get(store, "durable")
    assert File.exists?(path)
  end

  defp eventually(fun, attempts \\ 100)
  defp eventually(_fun, 0), do: false

  defp eventually(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(10)
      eventually(fun, attempts - 1)
    end
  end
end
