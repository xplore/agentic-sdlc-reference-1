import { useEffect, useRef, useState, type FormEvent, type KeyboardEvent } from 'react';
import { TagChip } from './TagChip';
import { ApiError, STATUS_LABEL, tasksApi } from '../api/tasks';
import type { StatusHistoryEntry, Task, TaskEdit, TaskStatus } from '../api/tasks';

const NEXT: Record<TaskStatus, TaskStatus> = {
  TODO: 'IN_PROGRESS',
  IN_PROGRESS: 'DONE',
  DONE: 'TODO',
};

interface Props {
  tasks: Task[];
  searching?: boolean;
  tagFiltered?: boolean;
  assigneeFiltered?: boolean;
  statusFiltered?: boolean;
  onAssigneeChange?: (id: string, assignee: string | null) => Promise<boolean> | void;
  onTagClick?: (name: string) => void;
  onStatusChange: (id: string, status: TaskStatus) => void;
  onDueDateChange: (id: string, dueDate: string | null) => void;
  /** Deletes a task; resolves false when it failed, so the confirmation stays open. */
  onDelete: (id: string) => Promise<boolean> | void;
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
    ? `${STATUS_LABEL[entry.fromStatus]} → ${STATUS_LABEL[entry.toStatus]}`
    : `Created as ${STATUS_LABEL[entry.toStatus]}`;
}

export function TaskList({
  tasks,
  searching = false,
  tagFiltered = false,
  assigneeFiltered = false,
  statusFiltered = false,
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
  // One confirmation open at a time; one delete in flight for the whole list.
  const [confirmingId, setConfirmingId] = useState<string | null>(null);
  const [deleting, setDeleting] = useState(false);
  // Read synchronously so a double click in the same tick sends one request.
  const deletingRef = useRef(false);
  const cancelRef = useRef<HTMLButtonElement | null>(null);
  const deleteButtons = useRef(new Map<string, HTMLButtonElement>());

  // Focus the safe choice when a panel opens.
  useEffect(() => {
    if (confirmingId) cancelRef.current?.focus();
  }, [confirmingId]);

  // A refetch that no longer contains the task closes its confirmation (even while deleting).
  if (confirmingId && !tasks.some((t) => t.id === confirmingId)) {
    setConfirmingId(null);
  }

  async function confirmDelete(id: string) {
    if (deletingRef.current) return;
    deletingRef.current = true;
    setDeleting(true);
    let ok: boolean | void = false;
    try {
      ok = await onDelete(id);
    } catch {
      ok = false;
    } finally {
      deletingRef.current = false;
      setDeleting(false);
    }
    if (ok !== false) setConfirmingId((current) => (current === id ? null : current));
  }

  function closeConfirm(id: string) {
    if (deletingRef.current) return;
    setConfirmingId(null);
    deleteButtons.current.get(id)?.focus();
  }

  function onPanelKeyDown(event: KeyboardEvent, id: string) {
    if (event.key !== 'Escape') return;
    event.stopPropagation();
    closeConfirm(id);
  }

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
  if (tasks.length === 0 && statusFiltered) {
    return <p className="empty">No tasks have this status.</p>;
  }
  if (tasks.length === 0) {
    return <p className="empty">No tasks yet. Add one above.</p>;
  }
  return (
    <ul className="task-list">
      {tasks.map((task) => (
        <li
          key={task.id}
          data-task-id={task.id}
          className={`task status-${task.status.toLowerCase()}${task.overdue ? ' overdue' : ''}`}
        >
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
                  aria-label={`Move "${task.title}" to ${STATUS_LABEL[NEXT[task.status]]}`}
                  onClick={() => onStatusChange(task.id, NEXT[task.status])}
                >
                  {STATUS_LABEL[task.status]}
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
                  ref={(el) => {
                    if (el) deleteButtons.current.set(task.id, el);
                    else deleteButtons.current.delete(task.id);
                  }}
                  aria-label={`Delete "${task.title}"`}
                  aria-expanded={confirmingId === task.id}
                  aria-disabled={deleting || undefined}
                  onClick={() => {
                    if (deletingRef.current) return;
                    setConfirmingId(task.id);
                  }}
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
                aria-disabled={(deleting && confirmingId === task.id) || undefined}
                aria-label={`Edit "${task.title}"`}
                onClick={() => {
                  if (deletingRef.current && confirmingId === task.id) return;
                  if (confirmingId === task.id) setConfirmingId(null);
                  setEditing({
                    id: task.id,
                    version: task.version,
                    title: task.title,
                    description: task.description ?? '',
                    error: null,
                    conflict: false,
                    busy: false,
                  });
                }}
              >
                Edit
              </button>
            )}
          </div>
          {confirmingId === task.id && (
            <div
              className="delete-confirm"
              role="alertdialog"
              aria-label={`Confirm delete "${task.title}"`}
              aria-describedby={`delete-desc-${task.id}`}
              onKeyDown={(e) => onPanelKeyDown(e, task.id)}
            >
              <p id={`delete-desc-${task.id}`}>
                Delete task "{task.title}"? Its history is deleted too. This cannot be undone.
              </p>
              {/* Cancel first: it takes focus on open, and Tab then reaches Confirm. */}
              <button
                type="button"
                ref={cancelRef}
                aria-disabled={deleting || undefined}
                onClick={() => closeConfirm(task.id)}
              >
                Cancel delete
              </button>
              <button
                type="button"
                className="danger"
                aria-disabled={deleting || undefined}
                onClick={() => void confirmDelete(task.id)}
              >
                Confirm delete
              </button>
            </div>
          )}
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
