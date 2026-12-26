import { useCallback, useEffect, useRef, useState } from 'react';
import { flushSync } from 'react-dom';
import {
  ApiError,
  tasksApi,
  type NewTask,
  type Task,
  type TaskEdit,
  type TaskSort,
  type TaskStatus,
  STATUS_LABEL,
} from './api/tasks';
import { StatusFilter } from './components/StatusFilter';
import { AssigneeFilter } from './components/AssigneeFilter';
import { SortSelect } from './components/SortSelect';
import { TagManager } from './components/TagManager';
import { TagFilterBar } from './components/TagFilterBar';
import { TaskForm } from './components/TaskForm';
import { TaskList } from './components/TaskList';
import { TaskSearch } from './components/TaskSearch';

const SEARCH_DEBOUNCE_MS = 300;

const messageOf = (e: unknown) => (e instanceof Error ? e.message : String(e));

const addIfAbsent = (list: Task[], task: Task) => (list.some((t) => t.id === task.id) ? list : [task, ...list]);

// Tasks created while the list was loading are already in state; keep them once, on top.
const mergeLoaded = (loaded: Task[], current: Task[]) => [
  ...current.filter((c) => !loaded.some((t) => t.id === c.id)),
  ...loaded,
];

export default function App() {
  const [tasks, setTasks] = useState<Task[]>([]);
  const [error, setError] = useState<string | null>(null);
  // Polite announcement of a finished delete; always rendered so screen readers pick up changes.
  const [status, setStatus] = useState('');
  const statusRef = useRef<HTMLParagraphElement>(null);
  const [loading, setLoading] = useState(true);
  const [query, setQuery] = useState('');
  // The latest search text, readable from timers and callbacks that would otherwise see a stale render.
  const queryRef = useRef('');
  // The trimmed text the list on screen was last loaded with ('' = unfiltered).
  const [searched, setSearched] = useState('');
  const searchedRef = useRef('');
  const [activeTags, setActiveTags] = useState<string[]>([]);
  const activeTagsRef = useRef<string[]>([]);
  const [assigneeText, setAssigneeText] = useState('');
  const [unassigned, setUnassigned] = useState(false);
  // The assignee filter the list on screen was loaded with: undefined = none, '' = unassigned.
  const assigneeRef = useRef<string | undefined>(undefined);
  const [assigneeFiltered, setAssigneeFiltered] = useState(false);
  // undefined = newest first (the server default).
  const [sort, setSort] = useState<TaskSort | undefined>(undefined);
  const sortRef = useRef<TaskSort | undefined>(undefined);
  // The status chosen (shown in the select) and the status of the list last applied.
  const [statusFilter, setStatusFilter] = useState<TaskStatus | undefined>(undefined);
  const statusFilterRef = useRef<TaskStatus | undefined>(undefined);
  const lastAppliedStatus = useRef<TaskStatus | undefined>(undefined);
  const [managingTags, setManagingTags] = useState(false);
  // Renames and deletions made in Manage tags, applied to the filter when the user returns.
  const tagChanges = useRef<{ renames: Map<string, string>; deleted: Set<string> } | null>(null);
  const mounted = useRef(false);
  // Bumped when the initial load, a search or a refetch starts; only the newest response is applied.
  const requestSeq = useRef(0);

  const run = useCallback(async (action: () => Promise<void>) => {
    setError(null);
    try {
      await action();
    } catch (e) {
      setError(messageOf(e));
    }
  }, []);

  // Requests the list with the current filters. Resolves null when a newer request owns the list
  // (success or failure). A failure of the newest request puts the status filter back to the one
  // of the list on screen, then rethrows.
  const fetchList = useCallback(async (text: string): Promise<Task[] | null> => {
    const id = ++requestSeq.current;
    const requestedStatus = statusFilterRef.current;
    try {
      const loaded = await tasksApi.list({
        q: text,
        tags: activeTagsRef.current,
        assignee: assigneeRef.current,
        sort: sortRef.current,
        status: requestedStatus,
      });
      if (id !== requestSeq.current) return null;
      lastAppliedStatus.current = requestedStatus;
      return loaded;
    } catch (e) {
      if (id !== requestSeq.current) return null;
      statusFilterRef.current = lastAppliedStatus.current;
      setStatusFilter(lastAppliedStatus.current);
      throw e;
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
      fetchList(text)
        .then((loaded) => {
          if (!loaded) return;
          searchedRef.current = text;
          setError(null);
          setTasks(loaded);
          setSearched(text);
          setLoading(false);
        })
        .catch((e: unknown) => {
          setError(messageOf(e));
          setLoading(false);
        });
    }, SEARCH_DEBOUNCE_MS);
    return () => clearTimeout(timer);
  }, [query, fetchList]);

  // Reloads the list with the current search text, tags and assignee, all read from refs.
  const reload = useCallback(() => {
    const text = queryRef.current.trim();
    void run(async () => {
      const loaded = await fetchList(text);
      if (!loaded) return;
      searchedRef.current = text;
      setTasks(loaded);
      setSearched(text);
      setLoading(false);
    });
  }, [run, fetchList]);

  const applyStatusFilter = (next: TaskStatus | undefined) => {
    statusFilterRef.current = next;
    setStatusFilter(next);
    reload();
  };

  const applyAssignee = useCallback(
    (next: string | undefined) => {
      if (next === assigneeRef.current) return;
      assigneeRef.current = next;
      setAssigneeFiltered(next !== undefined);
      reload();
    },
    [reload],
  );

  useEffect(() => {
    // Typing in the filter is debounced like search; the toggle applies at once.
    const next = assigneeText.trim() || undefined;
    if (unassigned || next === assigneeRef.current) return;
    const timer = setTimeout(() => applyAssignee(next), SEARCH_DEBOUNCE_MS);
    return () => clearTimeout(timer);
  }, [assigneeText, unassigned, applyAssignee]);

  const applySort = (next: TaskSort | undefined) => {
    sortRef.current = next;
    setSort(next);
    reload();
  };

  const toggleUnassigned = (on: boolean) => {
    setUnassigned(on);
    setAssigneeText('');
    applyAssignee(on ? '' : undefined);
  };

  const applyTags = (next: string[]) => {
    activeTagsRef.current = next;
    setActiveTags(next);
    reload();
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

  const recordTagChange = (change: (c: { renames: Map<string, string>; deleted: Set<string> }) => void) => {
    tagChanges.current ??= { renames: new Map(), deleted: new Set() };
    change(tagChanges.current);
  };

  const leaveTagManager = () => {
    const changes = tagChanges.current;
    tagChanges.current = null;
    setManagingTags(false);
    if (!changes) return;
    const next = activeTagsRef.current
      .filter((t) => !changes.deleted.has(t.toLowerCase()))
      .map((t) => changes.renames.get(t.toLowerCase()) ?? t);
    // Refetch even when the filter is unchanged: task tags on screen may be stale.
    applyTags(next);
  };

  // Reloads the list with the filters and sort the list on screen was loaded with.
  const refetchCurrent = async (): Promise<Task[] | null> => {
    const loaded = await fetchList(searchedRef.current);
    if (loaded) setTasks(loaded);
    return loaded;
  };

  // Resolves false when nothing was created, so the form keeps what the user typed.
  const create = async (task: NewTask): Promise<boolean> => {
    setError(null);
    setStatus('');
    let created: Task;
    try {
      created = await tasksApi.create(task);
    } catch (e) {
      setError(messageOf(e));
      return false;
    }
    if (
      searchedRef.current ||
      activeTagsRef.current.length > 0 ||
      assigneeRef.current !== undefined ||
      sortRef.current !== undefined ||
      statusFilterRef.current !== undefined
    ) {
      // Only the server knows whether the new task matches the filters and where the sort puts it.
      try {
        const loaded = await refetchCurrent();
        if (loaded && !loaded.some((t) => t.id === created.id)) {
          setStatus(`Created "${created.title}". It is not shown, because it does not match the filters.`);
        }
      } catch (e) {
        // The task exists, so the form is cleared to avoid a duplicate.
        setError(`Your task was created, but the list could not be refreshed. Reason: ${messageOf(e)}`);
      }
    } else {
      setTasks((prev) => addIfAbsent(prev, created));
    }
    return true;
  };

  const changeStatus = (id: string, next: TaskStatus) => {
    setStatus('');
    return run(async () => {
      const updated = await tasksApi.updateStatus(id, next);
      const chosen = statusFilterRef.current;
      if (chosen === undefined || updated.status === chosen) {
        setTasks((prev) => prev.map((t) => (t.id === id ? updated : t)));
        return;
      }
      const focusWasOnTask = document.activeElement?.closest('li[data-task-id]')?.getAttribute('data-task-id') === id;
      // Flushed so the task is gone before focus moves; otherwise removal would drop focus on body.
      flushSync(() => {
        setTasks((prev) => prev.filter((t) => t.id !== id));
        setStatus(`Moved "${updated.title}" to ${STATUS_LABEL[updated.status]}.`);
      });
      if (focusWasOnTask) statusRef.current?.focus();
    });
  };

  const changeDueDate = (id: string, dueDate: string | null) =>
    run(async () => {
      const updated = await tasksApi.updateDueDate(id, dueDate);
      setTasks((prev) => prev.map((t) => (t.id === id ? updated : t)));
      // The due date decides the position when sorted by it; only the server knows the new order.
      if (sortRef.current !== undefined) await refetchCurrent();
    });

  const changeAssignee = async (id: string, assignee: string | null): Promise<boolean> => {
    setError(null);
    try {
      const updated = await tasksApi.setAssignee(id, assignee);
      setTasks((prev) => prev.map((t) => (t.id === id ? updated : t)));
      return true;
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
      return false;
    }
  };

  // Errors go back to the edit form, which shows them, instead of the page-level error.
  const edit = async (id: string, input: TaskEdit) => {
    const updated = await tasksApi.update(id, input);
    setError(null);
    // Replace first so the saved task is on screen (with its new version) even if the refetch fails.
    setTasks((prev) => prev.map((t) => (t.id === id ? updated : t)));
    // The new text may no longer match the search; only the server knows.
    if (searchedRef.current) reload();
  };

  // Errors of the save itself go back to the tags form (rethrown); a failed refetch after a
  // successful save is a page-level error and does not reject, so the form closes.
  const editTags = async (id: string, tags: string[]) => {
    setStatus('');
    const updated = await tasksApi.setTags(id, tags);
    setError(null);
    setTasks((prev) => prev.map((t) => (t.id === id ? updated : t)));
    if (activeTagsRef.current.length === 0) return;
    // The task may no longer match the tag filter; only the server knows.
    try {
      const loaded = await fetchList(searchedRef.current);
      if (!loaded) return;
      if (loaded.some((t) => t.id === id)) {
        setTasks(loaded);
        return;
      }
      const active = document.activeElement;
      const focusWasInForm = active == null || active === document.body || active.closest('.tags-form') != null;
      // Flushed so the form is gone before focus moves; otherwise removal would drop focus on body.
      flushSync(() => {
        setTasks(loaded);
        setStatus(`Updated tags of "${updated.title}". It is not shown, because it does not match the filters.`);
      });
      if (focusWasInForm) statusRef.current?.focus();
    } catch (e) {
      setError(`The tags were saved, but the list could not be refreshed. Reason: ${messageOf(e)}`);
    }
  };

  // Resolves false after showing the error, so the confirmation stays open.
  const remove = async (id: string): Promise<boolean> => {
    // Captured now: the task may leave the list before the answer arrives.
    const title = tasks.find((t) => t.id === id)?.title ?? '';
    setError(null);
    setStatus('');
    try {
      await tasksApi.remove(id);
    } catch (e) {
      // 404: the task is already gone, which is what the user wanted.
      if (!(e instanceof ApiError && e.status === 404)) {
        setError(`Could not delete "${title}". Reason: ${messageOf(e)}`);
        return false;
      }
    }
    const focusWasInPanel = document.activeElement?.closest('.delete-confirm') != null;
    // Flushed so the panel is gone before focus moves; otherwise removal would drop focus on body.
    flushSync(() => {
      setTasks((prev) => prev.filter((t) => t.id !== id));
      setStatus(`Deleted "${title}".`);
    });
    if (focusWasInPanel) statusRef.current?.focus();
    return true;
  };

  if (managingTags) {
    return (
      <main>
        <h1>TaskFlow</h1>
        <TagManager
          onRenamed={(from, to) =>
            recordTagChange((c) => {
              const key = from.toLowerCase();
              // A tag renamed twice ends at its last name; chains of renames keep the original key.
              const origin = [...c.renames.entries()].find(([, v]) => v.toLowerCase() === key)?.[0] ?? key;
              c.renames.set(origin, to);
            })
          }
          onDeleted={(name) =>
            recordTagChange((c) => {
              const key = name.toLowerCase();
              const origin = [...c.renames.entries()].find(([, v]) => v.toLowerCase() === key)?.[0] ?? key;
              c.renames.delete(origin);
              c.deleted.add(origin);
            })
          }
          onColorChanged={() => recordTagChange(() => {})}
          onBack={leaveTagManager}
        />
      </main>
    );
  }

  return (
    <main>
      <h1>TaskFlow</h1>
      <button type="button" onClick={() => setManagingTags(true)}>
        Manage tags
      </button>
      <TaskForm onCreate={create} />
      {error && (
        <p role="alert" className="error">
          {error}
        </p>
      )}
      <p role="status" tabIndex={-1} ref={statusRef}>
        {status}
      </p>
      <TaskSearch
        value={query}
        onChange={(value) => {
          queryRef.current = value;
          setQuery(value);
        }}
      />
      <AssigneeFilter
        text={assigneeText}
        unassigned={unassigned}
        onTextChange={setAssigneeText}
        onUnassignedChange={toggleUnassigned}
      />
      <SortSelect value={sort} onChange={applySort} />
      <StatusFilter value={statusFilter} onChange={applyStatusFilter} />
      <TagFilterBar tags={activeTags} onClear={() => applyTags([])} />
      {loading ? (
        <p>Loading…</p>
      ) : (
        <TaskList
          tasks={tasks}
          searching={searched !== ''}
          tagFiltered={activeTags.length > 0}
          assigneeFiltered={assigneeFiltered}
          statusFiltered={statusFilter !== undefined}
          onAssigneeChange={changeAssignee}
          onTagClick={toggleTag}
          onStatusChange={changeStatus}
          onDueDateChange={changeDueDate}
          onDelete={remove}
          onEdit={edit}
          onEditTags={editTags}
          onReload={reload}
        />
      )}
    </main>
  );
}
