export type TaskStatus = 'TODO' | 'IN_PROGRESS' | 'DONE';

export interface Task {
  id: string;
  title: string;
  description: string | null;
  status: TaskStatus;
  dueDate: string | null;
  overdue: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface NewTask {
  title: string;
  description?: string;
  dueDate?: string;
}

const BASE = '/api/tasks';

async function handle<T>(response: Response): Promise<T> {
  if (!response.ok) {
    let detail = `${response.status} ${response.statusText}`;
    try {
      const problem = (await response.json()) as { detail?: string };
      if (problem.detail) detail = problem.detail;
    } catch {
      // body was not JSON; keep the status text
    }
    throw new Error(detail);
  }
  return (response.status === 204 ? undefined : await response.json()) as T;
}

export const tasksApi = {
  list: (): Promise<Task[]> => fetch(BASE).then((r) => handle<Task[]>(r)),

  create: (task: NewTask): Promise<Task> =>
    fetch(BASE, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(task),
    }).then((r) => handle<Task>(r)),

  updateStatus: (id: string, status: TaskStatus): Promise<Task> =>
    fetch(`${BASE}/${id}/status`, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ status }),
    }).then((r) => handle<Task>(r)),

  updateDueDate: (id: string, dueDate: string | null): Promise<Task> =>
    fetch(`${BASE}/${id}/due-date`, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ dueDate }),
    }).then((r) => handle<Task>(r)),

  remove: (id: string): Promise<void> => fetch(`${BASE}/${id}`, { method: 'DELETE' }).then((r) => handle<void>(r)),
};
