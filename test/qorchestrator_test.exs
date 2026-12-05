defmodule QOrchestrator.TestExecutor do
  @behaviour QOrchestrator.Executor

  @impl true
  def run(_job_id, %{action: :crash}, _attempt), do: exit(:simulated_worker_crash)
  def run(_job_id, %{action: :retry_once}, 1), do: {:error, :temporary}

  def run(job_id, %{action: :supervisor_recovery, parent: parent}, 1) do
    send(parent, {:worker_started, job_id, 1})
    Process.sleep(5_000)
    {:ok, :unexpected}
  end

  def run(job_id, %{action: :supervisor_recovery, parent: parent}, 2) do
    send(parent, {:worker_started, job_id, 2})
    {:ok, :recovered_after_restart}
  end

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
      {:ok, job} = Job.new("job-#{id}", %{action: :sleep, milliseconds: 5_000})
      assert {:ok, _} = Scheduler.submit(scheduler, job)
    end

    assert eventually(fn ->
             %{active: 2, queued: 4} = Scheduler.stats(scheduler)
           end)
  end

  test "rejects submissions when the pending queue is full", %{
    store: store,
    task_supervisor: task_supervisor
  } do
    scheduler =
      String.to_atom("qorch_backpressure_scheduler_#{System.unique_integer([:positive])}")

    {:ok, pid} =
      Scheduler.start_link(
        name: scheduler,
        store: store,
        task_supervisor: task_supervisor,
        executor: QOrchestrator.TestExecutor,
        max_concurrency: 1,
        max_queue_size: 1,
        retry_base_ms: 1
      )

    on_exit(fn ->
      if Process.alive?(pid), do: GenServer.stop(pid)
    end)

    {:ok, first} = Job.new("first", %{action: :sleep, milliseconds: 5_000})
    {:ok, second} = Job.new("second", %{action: :sleep, milliseconds: 5_000})
    {:ok, third} = Job.new("third", %{value: 3})

    assert {:ok, _} = Scheduler.submit(scheduler, first)
    assert eventually(fn -> Scheduler.stats(scheduler).active == 1 end)
    assert {:ok, _} = Scheduler.submit(scheduler, second)
    assert {:error, :queue_full} = Scheduler.submit(scheduler, third)
    assert %{active: 1, queued: 1, max_queue_size: 1} = Scheduler.stats(scheduler)

    assert {:ok, _} = Scheduler.cancel(scheduler, "first")
    assert {:ok, _} = Scheduler.cancel(scheduler, "second")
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

  test "recovers an interrupted running job from persisted state", %{
    store: store,
    task_supervisor: task_supervisor
  } do
    scheduler = String.to_atom("qorch_recovery_scheduler_#{System.unique_integer([:positive])}")
    {:ok, job} = Job.new("recover", %{value: :recovered}, max_attempts: 2)
    interrupted = Job.transition(job, :running, attempt: 1)
    assert :ok = Store.put(store, interrupted)

    {:ok, pid} =
      Scheduler.start_link(
        name: scheduler,
        store: store,
        task_supervisor: task_supervisor,
        executor: QOrchestrator.TestExecutor,
        max_concurrency: 2,
        retry_base_ms: 1
      )

    on_exit(fn ->
      if Process.alive?(pid), do: GenServer.stop(pid)
    end)

    assert eventually(fn ->
             {:ok, recovered} = Scheduler.get(scheduler, "recover")
             recovered.status == :completed and recovered.attempt == 2
           end)
  end

  test "restarts the task supervisor and recovers running work after scheduler failure", %{
    store: store
  } do
    suffix = System.unique_integer([:positive])
    supervisor_name = String.to_atom("qorch_runtime_supervisor_#{suffix}")
    scheduler_name = String.to_atom("qorch_runtime_scheduler_#{suffix}")
    task_supervisor_name = String.to_atom("qorch_runtime_tasks_#{suffix}")

    start_supervised!(
      {QOrchestrator.RuntimeSupervisor,
       name: supervisor_name,
       scheduler_name: scheduler_name,
       task_supervisor_name: task_supervisor_name,
       store: store,
       executor: QOrchestrator.TestExecutor,
       max_concurrency: 1,
       max_queue_size: 8,
       retry_base_ms: 1}
    )

    old_scheduler = Process.whereis(scheduler_name)
    old_task_supervisor = Process.whereis(task_supervisor_name)

    {:ok, job} =
      Job.new(
        "supervisor-recovery",
        %{action: :supervisor_recovery, parent: self()},
        max_attempts: 3
      )

    assert {:ok, _} = Scheduler.submit(scheduler_name, job)
    assert_receive {:worker_started, "supervisor-recovery", 1}, 1_000

    Process.exit(old_scheduler, :kill)

    assert eventually(fn ->
             new_scheduler = Process.whereis(scheduler_name)
             new_task_supervisor = Process.whereis(task_supervisor_name)

             is_pid(new_scheduler) and new_scheduler != old_scheduler and
               is_pid(new_task_supervisor) and new_task_supervisor != old_task_supervisor
           end)

    assert_receive {:worker_started, "supervisor-recovery", 2}, 1_000

    assert eventually(fn ->
             {:ok, recovered} = Scheduler.get(scheduler_name, "supervisor-recovery")

             recovered.status == :completed and recovered.attempt == 2 and
               recovered.result == :recovered_after_restart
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

defmodule QOrchestrator.TestPortCodec do
  @behaviour QOrchestrator.Transport.Codec

  @impl true
  def encode_request(payload, request_id) when is_binary(payload) do
    {:ok, <<request_id::unsigned-big-64, payload::binary>>}
  end

  @impl true
  def decode_reply(<<request_id::unsigned-big-64, payload::binary>>) do
    {:ok, request_id, payload}
  end

  def decode_reply(_), do: {:error, :invalid_test_frame}
end

defmodule QOrchestrator.TransportPortTest do
  use ExUnit.Case, async: false

  alias QOrchestrator.Transport.Port, as: SidecarPort

  test "serializes writes and correlates packet-4 replies" do
    executable = System.find_executable("cat")
    assert executable

    name = String.to_atom("qorch_port_#{System.unique_integer([:positive])}")

    {:ok, pid} =
      SidecarPort.start_link(
        name: name,
        executable: executable,
        codec: QOrchestrator.TestPortCodec
      )

    on_exit(fn ->
      if Process.alive?(pid), do: GenServer.stop(pid)
    end)

    assert {:ok, "alpha"} = SidecarPort.request(name, "alpha")
    assert {:ok, "beta"} = SidecarPort.request(name, "beta")

    results =
      1..16
      |> Enum.map(fn index ->
        Task.async(fn -> SidecarPort.request(name, Integer.to_string(index)) end)
      end)
      |> Task.await_many()

    assert results ==
             Enum.map(1..16, fn index -> {:ok, Integer.to_string(index)} end)
  end

  test "returns a typed timeout when the sidecar does not reply" do
    executable = System.find_executable("sleep")
    assert executable

    name = String.to_atom("qorch_slow_port_#{System.unique_integer([:positive])}")

    {:ok, pid} =
      SidecarPort.start_link(
        name: name,
        executable: executable,
        args: ["2"],
        codec: QOrchestrator.TestPortCodec
      )

    on_exit(fn ->
      if Process.alive?(pid), do: GenServer.stop(pid)
    end)

    assert {:error, :timeout} = SidecarPort.request(name, "no-reply", 20)
  end

  test "restarts the sidecar port owner after an owner crash" do
    executable = System.find_executable("cat")
    assert executable

    suffix = System.unique_integer([:positive])
    supervisor = String.to_atom("qorch_transport_supervisor_#{suffix}")
    port_name = String.to_atom("qorch_transport_port_#{suffix}")

    start_supervised!(
      {QOrchestrator.Transport.Supervisor,
       name: supervisor,
       port_name: port_name,
       executable: executable,
       codec: QOrchestrator.TestPortCodec}
    )

    old_pid = Process.whereis(port_name)
    assert is_pid(old_pid)
    Process.exit(old_pid, :kill)

    assert eventually(fn ->
             new_pid = Process.whereis(port_name)
             is_pid(new_pid) and new_pid != old_pid
           end)

    assert {:ok, "after-restart"} =
             QOrchestrator.Transport.Port.request(port_name, "after-restart")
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
