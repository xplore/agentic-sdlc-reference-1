import type { Task, TaskStatus } from '../api/tasks';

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
  onStatusChange: (id: string, status: TaskStatus) => void;
  onDueDateChange: (id: string, dueDate: string | null) => void;
  onDelete: (id: string) => void;
}

export function TaskList({ tasks, onStatusChange, onDueDateChange, onDelete }: Props) {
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
          </div>
          <div className="actions">
            <input
              type="date"
              aria-label={`Due date for "${task.title}"`}
              value={task.dueDate ?? ''}
              onChange={(e) => onDueDateChange(task.id, e.target.value || null)}
            />
            <button
              type="button"
              aria-label={`Move "${task.title}" to ${LABEL[NEXT[task.status]]}`}
              onClick={() => onStatusChange(task.id, NEXT[task.status])}
            >
              {LABEL[task.status]}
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
        </li>
      ))}
    </ul>
  );
}
