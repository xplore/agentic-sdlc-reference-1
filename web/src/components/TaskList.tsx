import { useState, type FormEvent } from 'react';
import { TagChip } from './TagChip';
import { ApiError, tasksApi } from '../api/tasks';
import type { StatusHistoryEntry, Task, TaskEdit, TaskStatus } from '../api/tasks';

const NEXT: Record<TaskStatus, TaskStatus> = {
  TODO: 'IN_PROGRESS',
  IN_PROGRESS: 'DONE',
  DONE: 'TODO',
};

const LABEL: Record<TaskStatus, string> = {
  TODO: 'To do',
  IN_PROGRESS: 'In progress',
  DONE: 'Done',
};

interface Props {
  tasks: Task[];
  searching?: boolean;
  tagFiltered?: boolean;
  assigneeFiltered?: boolean;
  onAssigneeChange?: (id: string, assignee: string | null) => Promise<boolean> | void;
  onTagClick?: (name: string) => void;
  onStatusChange: (id: string, status: TaskStatus) => void;
  onDueDateChange: (id: string, dueDate: string | null) => void;
  onDelete: (id: string) => void;
  /** Saves an edit; rejects with the server's error (an ApiError with status 409 on a conflict). */
  onEdit?: (id: string, edit: TaskEdit) => Promise<void>;
  /** Refetches the list with the current filters; used after a conflict. */
  onReload?: () => void;
}

// The task as it was when the form was opened: its version is what Save sends, even if the list
// has been refetched since.
interface EditState {
  id: string;
  version: number;
  title: string;
  description: string;
  error: string | null;
  conflict: boolean;
  busy: boolean;
}

type HistoryState = { entries: StatusHistoryEntry[] } | { error: string };

function describe(entry: StatusHistoryEntry): string {
  return entry.fromStatus
    ? `${LABEL[entry.fromStatus]} → ${LABEL[entry.toStatus]}`
    : `Created as ${LABEL[entry.toStatus]}`;
}

export function TaskList({
  tasks,
  searching = false,
  tagFiltered = false,
  assigneeFiltered = false,
  onAssigneeChange,
  onTagClick,
  onStatusChange,
  onDueDateChange,
  onDelete,
  onEdit,
  onReload,
}: Props) {
  const [open, setOpen] = useState<Set<string>>(new Set());
  const [histories, setHistories] = useState<Record<string, HistoryState>>({});

  const [editing, setEditing] = useState<EditState | null>(null);

  // A refetch that no longer contains the task being edited closes its form.
  // Adjusted during render (React's documented pattern) rather than in an effect.
  if (editing && !tasks.some((t) => t.id === editing.id)) {
    setEditing(null);
  }

  async function saveEdit(event: FormEvent) {
    event.preventDefault();
    if (!editing || !onEdit || editing.busy) return;
    const { id, version, title, description } = editing;
    if (!title.trim()) {
      setEditing({ ...editing, error: 'Title must not be blank.', conflict: false });
      return;
    }
    setEditing({ ...editing, busy: true, error: null, conflict: false });
    try {
      await onEdit(id, { title: title.trim(), description, version });
      setEditing((current) => (current?.id === id ? null : current));
    } catch (e) {
      const message = e instanceof Error ? e.message : String(e);
      const conflict = e instanceof ApiError && e.status === 409;
      setEditing((current) => (current?.id === id ? { ...current, busy: false, error: message, conflict } : current));
    }
  }

  async function toggleHistory(id: string) {
    const wasOpen = open.has(id);
    setOpen((prev) => {
      const next = new Set(prev);
      if (wasOpen) next.delete(id);
      else next.add(id);
      return next;
    });
    // Loaded on every expand so a status change made since is not hidden by a stale list.
    if (wasOpen) return;
    try {
      const entries = await tasksApi.history(id);
      setHistories((prev) => ({ ...prev, [id]: { entries } }));
    } catch {
      setHistories((prev) => ({ ...prev, [id]: { error: 'Could not load history.' } }));
    }
  }

  if (tasks.length === 0 && assigneeFiltered) {
    return <p className="empty">No tasks match the assignee filter.</p>;
  }
  if (tasks.length === 0 && tagFiltered) {
    return <p className="empty">No tasks have the selected tags.</p>;
  }
  if (tasks.length === 0 && searching) {
    return <p className="empty">No tasks match your search.</p>;
  }
  if (tasks.length === 0) {
    return <p className="empty">No tasks yet. Add one above.</p>;
  }
  return (
    <ul className="task-list">
      {tasks.map((task) => (
        <li key={task.id} className={`task status-${task.status.toLowerCase()}${task.overdue ? ' overdue' : ''}`}>
          {editing?.id === task.id ? (
            <form className="edit-form" aria-label={`Edit "${task.title}"`} onSubmit={(e) => void saveEdit(e)}>
              <input
                aria-label="Edit title"
                value={editing.title}
                maxLength={200}
                onChange={(e) => setEditing({ ...editing, title: e.target.value })}
              />
              <textarea
                aria-label="Edit description"
                value={editing.description}
                maxLength={2000}
                onChange={(e) => setEditing({ ...editing, description: e.target.value })}
              />
              {editing.error && (
                <p role="alert" className="error">
                  {editing.error}
                </p>
              )}
              {editing.conflict && (
                <button
                  type="button"
                  onClick={() => {
                    setEditing(null);
                    onReload?.();
                  }}
                >
                  Reload
                </button>
              )}
              <button type="submit" disabled={editing.busy}>
                Save
              </button>
              <button type="button" onClick={() => setEditing(null)}>
                Cancel
              </button>
            </form>
          ) : (
            <div>
              <strong>{task.title}</strong>
              {task.overdue && <span className="overdue-badge">Overdue</span>}
              {task.description && <p>{task.description}</p>}
              {task.dueDate && <p className="due-date">Due {task.dueDate}</p>}
              <p className="assignee">{task.assignee ? `Assigned to ${task.assignee}` : 'Unassigned'}</p>
              {task.tags?.length > 0 && (
                <ul className="tags" aria-label="Tags">
                  {task.tags.map((tag) => (
                    <li key={tag.id}>
                      <TagChip name={tag.name} color={tag.color} onClick={() => onTagClick?.(tag.name)} />
                    </li>
                  ))}
                </ul>
              )}
            </div>
          )}
          <div className="actions">
            {editing?.id !== task.id && (
              <>
                <input
                  aria-label={`Assignee for "${task.title}"`}
                  key={`assignee-${task.assignee ?? 'none'}-${task.updatedAt}`}
                  defaultValue={task.assignee ?? ''}
                  maxLength={40}
                  onBlur={(e) => {
                    const value = e.target.value.trim();
                    if (value !== (task.assignee ?? '')) {
                      void Promise.resolve(onAssigneeChange?.(task.id, value || null)).then((ok) => {
                        // A rejected change (400) keeps the old value on screen.
                        if (ok === false) e.target.value = task.assignee ?? '';
                      });
                    }
                  }}
                />
                <input
                  type="date"
                  aria-label={`Due date for "${task.title}"`}
                  key={task.dueDate ?? 'none'}
                  defaultValue={task.dueDate ?? ''}
                  onBlur={(e) => {
                    // Commit on blur only: while typing, the browser may report an empty
                    // intermediate value, which must never clear the date. Use "Clear" for that.
                    const value = e.target.value;
                    if (value && value !== task.dueDate) {
                      onDueDateChange(task.id, value);
                    } else if (!value) {
                      e.target.value = task.dueDate ?? '';
                    }
                  }}
                />
                {task.dueDate && (
                  <button
                    type="button"
                    aria-label={`Clear due date for "${task.title}"`}
                    onClick={() => onDueDateChange(task.id, null)}
                  >
                    Clear
                  </button>
                )}
                <button
                  type="button"
                  aria-label={`Move "${task.title}" to ${LABEL[NEXT[task.status]]}`}
                  onClick={() => onStatusChange(task.id, NEXT[task.status])}
                >
                  {LABEL[task.status]}
                </button>
                <button
                  type="button"
                  aria-expanded={open.has(task.id)}
                  aria-label={`History for "${task.title}"`}
                  onClick={() => void toggleHistory(task.id)}
                >
                  History
                </button>
                <button
                  type="button"
                  className="danger"
                  aria-label={`Delete "${task.title}"`}
                  onClick={() => onDelete(task.id)}
                >
                  Delete
                </button>
              </>
            )}
            {onEdit && editing?.id !== task.id && (
              <button
                type="button"
                // One form at a time: opening another would drop the text typed in this one.
                disabled={editing !== null}
                aria-label={`Edit "${task.title}"`}
                onClick={() =>
                  setEditing({
                    id: task.id,
                    version: task.version,
                    title: task.title,
                    description: task.description ?? '',
                    error: null,
                    conflict: false,
                    busy: false,
                  })
                }
              >
                Edit
              </button>
            )}
          </div>
          {open.has(task.id) && (
            <div className="history">
              {!histories[task.id] ? (
                <p>Loading history…</p>
              ) : 'error' in histories[task.id] ? (
                <p>{(histories[task.id] as { error: string }).error}</p>
              ) : (histories[task.id] as { entries: StatusHistoryEntry[] }).entries.length === 0 ? (
                <p>No history yet.</p>
              ) : (
                <ul>
                  {(histories[task.id] as { entries: StatusHistoryEntry[] }).entries.map((e, i) => (
                    <li key={i}>
                      {describe(e)} <time dateTime={e.changedAt}>{new Date(e.changedAt).toLocaleString()}</time>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          )}
        </li>
      ))}
    </ul>
  );
}
