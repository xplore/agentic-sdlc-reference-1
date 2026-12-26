import { useEffect, useRef, useState, type FormEvent, type KeyboardEvent } from 'react';
import { TagChip } from './TagChip';
import { TagInput } from './TagInput';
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
  /** Saves the tags of a task; rejects with the server's error. */
  onEditTags?: (id: string, tags: string[]) => Promise<void>;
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

// A snapshot taken when the form opened; independent of the list, so refetches do not reset it.
interface TagEditState {
  id: string;
  original: string[];
  tags: string[];
  text: string;
  showPending: boolean;
  error: string | null;
  busy: boolean;
}

// Tag names are unique ignoring case, so equal lengths plus membership means equal sets.
const sameTags = (a: string[], b: string[]) => {
  const names = new Set(a.map((t) => t.toLowerCase()));
  return a.length === b.length && b.every((t) => names.has(t.toLowerCase()));
};

// Text typed but not added would be lost by a save, so the save is blocked with this alert.
function pendingAlert(state: TagEditState) {
  const text = state.text.trim();
  if (!state.showPending || !text) return null;
  return (
    <p role="alert" className="error">
      {`Press Enter to add "${text}", or clear it, before you save.`}
    </p>
  );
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
  onEditTags,
  onReload,
}: Props) {
  const [open, setOpen] = useState<Set<string>>(new Set());
  const [histories, setHistories] = useState<Record<string, HistoryState>>({});

  const [editing, setEditing] = useState<EditState | null>(null);
  const [tagEditing, setTagEditing] = useState<TagEditState | null>(null);
  const tagSavingRef = useRef(false);
  const tagInputRef = useRef<HTMLInputElement | null>(null);
  const editTagsButtons = useRef(new Map<string, HTMLButtonElement>());
  // Where focus goes after the next render: the tag input, or the "Edit tags" button of a task.
  const focusAfterRender = useRef<{ input: true } | { button: string } | null>(null);
  const tagFormId = tagEditing?.id;

  useEffect(() => {
    if (tagFormId) tagInputRef.current?.focus();
  }, [tagFormId]);

  useEffect(() => {
    const target = focusAfterRender.current;
    if (!target) return;
    if ('input' in target) {
      if (!tagEditing || tagEditing.busy) return;
      tagInputRef.current?.focus();
    } else {
      if (tagEditing) return;
      editTagsButtons.current.get(target.button)?.focus();
    }
    focusAfterRender.current = null;
  });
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

  // Same pattern for the tags form.
  if (tagEditing && !tasks.some((t) => t.id === tagEditing.id)) {
    setTagEditing(null);
  }

  function closeTagForm(id: string) {
    focusAfterRender.current = { button: id };
    setTagEditing(null);
  }

  function changeTagText(text: string) {
    setTagEditing((current) => {
      if (!current || current.text === text) return current;
      return { ...current, text, showPending: text.trim() ? current.showPending : false };
    });
  }

  async function saveTags(event: FormEvent) {
    event.preventDefault();
    if (!tagEditing || !onEditTags || tagSavingRef.current) return;
    const { id, original, tags, text } = tagEditing;
    if (text.trim()) {
      setTagEditing({ ...tagEditing, showPending: true });
      return;
    }
    if (sameTags(original, tags)) {
      closeTagForm(id);
      return;
    }
    tagSavingRef.current = true;
    setTagEditing({ ...tagEditing, busy: true, error: null });
    try {
      await onEditTags(id, tags);
      closeTagForm(id);
    } catch (e) {
      const message = e instanceof Error ? e.message : String(e);
      focusAfterRender.current = { input: true };
      setTagEditing((current) => (current?.id === id ? { ...current, busy: false, error: message } : current));
    } finally {
      tagSavingRef.current = false;
    }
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
              {tagEditing?.id === task.id ? (
                <form
                  className="edit-form tags-form"
                  aria-label={`Edit tags of "${task.title}"`}
                  onSubmit={(e) => void saveTags(e)}
                >
                  <fieldset disabled={tagEditing.busy}>
                    <TagInput
                      ref={tagInputRef}
                      value={tagEditing.tags}
                      onChange={(tags) => setTagEditing((current) => current && { ...current, tags })}
                      onTextChange={changeTagText}
                    />
                    {pendingAlert(tagEditing) ??
                      (tagEditing.error && (
                        <p role="alert" className="error">
                          {tagEditing.error}
                        </p>
                      ))}
                    <div className="tags-form-buttons">
                      <button type="submit">Save tags</button>
                      <button type="button" onClick={() => closeTagForm(task.id)}>
                        Cancel tags
                      </button>
                    </div>
                  </fieldset>
                </form>
              ) : (
                task.tags?.length > 0 && (
                  <ul className="tags" aria-label="Tags">
                    {task.tags.map((tag) => (
                      <li key={tag.id}>
                        <TagChip name={tag.name} color={tag.color} onClick={() => onTagClick?.(tag.name)} />
                      </li>
                    ))}
                  </ul>
                )
              )}
            </div>
          )}
          <div className="actions">
            {editing?.id !== task.id && tagEditing?.id !== task.id && (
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
            {onEditTags && editing?.id !== task.id && tagEditing?.id !== task.id && (
              <button
                type="button"
                disabled={editing !== null || tagEditing !== null}
                aria-disabled={(deleting && confirmingId === task.id) || undefined}
                aria-label={`Edit tags of "${task.title}"`}
                ref={(el) => {
                  if (el) editTagsButtons.current.set(task.id, el);
                  else editTagsButtons.current.delete(task.id);
                }}
                onClick={() => {
                  if (deletingRef.current && confirmingId === task.id) return;
                  if (confirmingId === task.id) setConfirmingId(null);
                  const names = task.tags.map((t) => t.name);
                  setTagEditing({
                    id: task.id,
                    original: names,
                    tags: names,
                    text: '',
                    showPending: false,
                    error: null,
                    busy: false,
                  });
                }}
              >
                Edit tags
              </button>
            )}
            {onEdit && editing?.id !== task.id && tagEditing?.id !== task.id && (
              <button
                type="button"
                // One form at a time: opening another would drop the text typed in this one.
                disabled={editing !== null || tagEditing !== null}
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
