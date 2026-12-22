import { useCallback, useEffect, useState } from 'react';
import { tasksApi, type NewTask, type Task, type TaskStatus } from './api/tasks';
import { TaskForm } from './components/TaskForm';
import { TaskList } from './components/TaskList';

const addIfAbsent = (list: Task[], task: Task) => (list.some((t) => t.id === task.id) ? list : [task, ...list]);

// Tasks created while the list was loading are already in state; keep them once, on top.
const mergeLoaded = (loaded: Task[], current: Task[]) => [
  ...current.filter((c) => !loaded.some((t) => t.id === c.id)),
  ...loaded,
];

export default function App() {
  const [tasks, setTasks] = useState<Task[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);

  const run = useCallback(async (action: () => Promise<void>) => {
    setError(null);
    try {
      await action();
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    }
  }, []);

  useEffect(() => {
    let cancelled = false;
    tasksApi
      .list()
      .then((loaded) => !cancelled && setTasks((prev) => mergeLoaded(loaded, prev)))
      .catch((e: unknown) => !cancelled && setError(e instanceof Error ? e.message : String(e)))
      .finally(() => !cancelled && setLoading(false));
    return () => {
      cancelled = true;
    };
  }, []);

  const create = (task: NewTask) =>
    run(async () => {
      const created = await tasksApi.create(task);
      setTasks((prev) => addIfAbsent(prev, created));
    });

  const changeStatus = (id: string, status: TaskStatus) =>
    run(async () => {
      const updated = await tasksApi.updateStatus(id, status);
      setTasks((prev) => prev.map((t) => (t.id === id ? updated : t)));
    });

  const changeDueDate = (id: string, dueDate: string | null) =>
    run(async () => {
      const updated = await tasksApi.updateDueDate(id, dueDate);
      setTasks((prev) => prev.map((t) => (t.id === id ? updated : t)));
    });

  const remove = (id: string) =>
    run(async () => {
      await tasksApi.remove(id);
      setTasks((prev) => prev.filter((t) => t.id !== id));
    });

  return (
    <main>
      <h1>TaskFlow</h1>
      <TaskForm onCreate={create} />
      {error && (
        <p role="alert" className="error">
          {error}
        </p>
      )}
      {loading ? (
        <p>Loading…</p>
      ) : (
        <TaskList tasks={tasks} onStatusChange={changeStatus} onDueDateChange={changeDueDate} onDelete={remove} />
      )}
    </main>
  );
}
