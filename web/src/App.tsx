import { useCallback, useEffect, useRef, useState } from 'react';
import { tasksApi, type NewTask, type Task, type TaskStatus } from './api/tasks';
import { TagFilterBar } from './components/TagFilterBar';
import { TaskForm } from './components/TaskForm';
import { TaskList } from './components/TaskList';
import { TaskSearch } from './components/TaskSearch';

const SEARCH_DEBOUNCE_MS = 300;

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
  const [query, setQuery] = useState('');
  // The trimmed text the list on screen was last loaded with ('' = unfiltered).
  const [searched, setSearched] = useState('');
  const searchedRef = useRef('');
  const [activeTags, setActiveTags] = useState<string[]>([]);
  const activeTagsRef = useRef<string[]>([]);
  const mounted = useRef(false);
  // Bumped when the initial load, a search or a refetch starts; only the newest response is applied.
  const requestSeq = useRef(0);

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
    const id = ++requestSeq.current;
    tasksApi
      .list()
      .then((loaded) => {
        // A search or refetch that started later owns the list; this slower response is stale.
        if (cancelled || id !== requestSeq.current) return;
        setTasks((prev) => mergeLoaded(loaded, prev));
        setLoading(false);
      })
      .catch((e: unknown) => {
        if (cancelled || id !== requestSeq.current) return;
        setError(e instanceof Error ? e.message : String(e));
        setLoading(false);
      });
    return () => {
      cancelled = true; // unmount: ignore the response
    };
  }, []);

  useEffect(() => {
    // The initial load is handled above; only later changes are debounced searches.
    if (!mounted.current) {
      mounted.current = true;
      return;
    }
    const text = query.trim();
    if (text === searchedRef.current) return;
    const timer = setTimeout(() => {
      const id = ++requestSeq.current;
      tasksApi
        .list({ q: text, tags: activeTagsRef.current })
        .then((loaded) => {
          if (id !== requestSeq.current) return;
          searchedRef.current = text;
          setTasks(loaded);
          setSearched(text);
          setLoading(false);
        })
        .catch((e: unknown) => {
          if (id !== requestSeq.current) return;
          setError(e instanceof Error ? e.message : String(e));
          setLoading(false);
        });
    }, SEARCH_DEBOUNCE_MS);
    return () => clearTimeout(timer);
  }, [query]);

  const applyTags = (next: string[]) => {
    activeTagsRef.current = next;
    setActiveTags(next);
    const text = query.trim();
    const id = ++requestSeq.current;
    void run(async () => {
      const loaded = await tasksApi.list({ q: text, tags: next });
      if (id !== requestSeq.current) return;
      searchedRef.current = text;
      setTasks(loaded);
      setSearched(text);
      setLoading(false);
    });
  };

  const toggleTag = (name: string) => {
    const key = name.toLowerCase();
    const current = activeTagsRef.current;
    applyTags(
      current.some((t) => t.toLowerCase() === key)
        ? current.filter((t) => t.toLowerCase() !== key)
        : [...current, name],
    );
  };

  const create = (task: NewTask) =>
    run(async () => {
      const created = await tasksApi.create(task);
      if (searchedRef.current || activeTagsRef.current.length > 0) {
        // Only the server knows whether the new task matches the active search and tag filter.
        const id = ++requestSeq.current;
        const loaded = await tasksApi.list({ q: searchedRef.current, tags: activeTagsRef.current });
        if (id === requestSeq.current) setTasks(loaded);
      } else {
        setTasks((prev) => addIfAbsent(prev, created));
      }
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
      <TaskSearch value={query} onChange={setQuery} />
      <TagFilterBar tags={activeTags} onClear={() => applyTags([])} />
      {loading ? (
        <p>Loading…</p>
      ) : (
        <TaskList
          tasks={tasks}
          searching={searched !== ''}
          tagFiltered={activeTags.length > 0}
          onTagClick={toggleTag}
          onStatusChange={changeStatus}
          onDueDateChange={changeDueDate}
          onDelete={remove}
        />
      )}
    </main>
  );
}
