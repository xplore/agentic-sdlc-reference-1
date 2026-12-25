import { useState } from 'react';
import { TagChip } from './TagChip';
import { tasksApi } from '../api/tasks';
import type { StatusHistoryEntry, Task, TaskStatus } from '../api/tasks';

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
}: Props) {
  const [open, setOpen] = useState<Set<string>>(new Set());
  const [histories, setHistories] = useState<Record<string, HistoryState>>({});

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
          <div className="actions">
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
