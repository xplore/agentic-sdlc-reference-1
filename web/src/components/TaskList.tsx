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
  onDelete: (id: string) => void;
}

export function TaskList({ tasks, onStatusChange, onDelete }: Props) {
  if (tasks.length === 0) {
    return <p className="empty">No tasks yet. Add one above.</p>;
  }
  return (
    <ul className="task-list">
      {tasks.map((task) => (
        <li key={task.id} className={`task status-${task.status.toLowerCase()}`}>
          <div>
            <strong>{task.title}</strong>
            {task.description && <p>{task.description}</p>}
          </div>
          <div className="actions">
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
