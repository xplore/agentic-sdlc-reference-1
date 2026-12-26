export type TaskStatus = 'TODO' | 'IN_PROGRESS' | 'DONE';

export const TASK_STATUSES: readonly TaskStatus[] = ['TODO', 'IN_PROGRESS', 'DONE'];

export const STATUS_LABEL: Record<TaskStatus, string> = {
  TODO: 'To do',
  IN_PROGRESS: 'In progress',
  DONE: 'Done',
};

/** Absent means the server default, newest first. */
export type TaskSort = 'DUE_DATE';

export interface Tag {
  id: number;
  name: string;
  color: string;
}

export interface Task {
  id: string;
  title: string;
  description: string | null;
  status: TaskStatus;
  dueDate: string | null;
  overdue: boolean;
  createdAt: string;
  updatedAt: string;
  tags: Tag[];
  assignee: string | null;
  version: number;
}

export interface TaskEdit {
  title: string;
  description: string;
  version: number;
}

/** An error response from the server; `status` lets callers tell a 409 conflict from the rest. */
export class ApiError extends Error {
  readonly status: number;
  constructor(message: string, status: number) {
    super(message);
    this.status = status;
  }
}

export interface StatusHistoryEntry {
  fromStatus: TaskStatus | null;
  toStatus: TaskStatus;
  changedAt: string;
}

export interface NewTask {
  title: string;
  description?: string;
  dueDate?: string;
  tags?: string[];
  assignee?: string | null;
}

const BASE = '/api/tasks';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * URL of one task. Ids come from the server, but they end up in a request path, so anything
 * other than a UUID is refused rather than allowed to change which endpoint is called.
 */
export function taskUrl(id: string, action?: 'status' | 'due-date' | 'assignee' | 'history' | 'tags'): string {
  if (!UUID.test(id)) throw new Error(`Invalid task id: ${id}`);
  const path = `${BASE}/${encodeURIComponent(id)}`;
  return action ? `${path}/${action}` : path;
}

/** Same limit as the server (TaskService.MAX_QUERY_LENGTH). */
export const MAX_QUERY_LENGTH = 100;

// No control characters, 1-100 characters (keep the 100 in step with MAX_QUERY_LENGTH).
const SEARCH_TEXT = /^[^\p{Cc}]{1,100}$/u;

// No control characters, 0-40 characters (empty = unassigned; keep the 40 in step with the server).
const ASSIGNEE_TEXT = /^[^\p{Cc}]{0,40}$/u;

/**
 * URL of the task list, optionally filtered by text. The text ends up in the query string, so it is
 * trimmed, length-limited like the server, and always percent-encoded.
 */
export function searchUrl(
  q?: string,
  tags: string[] = [],
  assignee?: string,
  sort?: TaskSort,
  status?: TaskStatus,
): string {
  const text = (q ?? '').trim();
  const params: string[] = [];
  if (text) {
    if (!SEARCH_TEXT.test(text)) throw new Error('Invalid search text');
    params.push(`q=${encodeURIComponent(text)}`);
  }
  for (const tag of tags) params.push(`tag=${encodeURIComponent(tag)}`);
  // undefined = no filter; '' = unassigned tasks (the server reads an empty value that way).
  if (assignee !== undefined) {
    const who = assignee.trim();
    if (!ASSIGNEE_TEXT.test(who)) throw new Error('Invalid assignee filter');
    params.push(`assignee=${encodeURIComponent(who)}`);
  }
  // The default order (newest first) is the server's default, so it is never sent.
  if (sort === 'DUE_DATE') params.push('sort=DUE_DATE');
  // undefined = all statuses, which is never sent; anything else must be a known status.
  if (status !== undefined) {
    if (!TASK_STATUSES.includes(status)) throw new Error('Invalid status filter');
    params.push(`status=${status}`);
  }
  return params.length ? `${BASE}?${params.join('&')}` : BASE;
}

async function handle<T>(response: Response): Promise<T> {
  if (!response.ok) {
    let detail = `${response.status} ${response.statusText}`;
    try {
      const problem = (await response.json()) as { detail?: string };
      if (problem.detail) detail = problem.detail;
    } catch {
      // body was not JSON; keep the status text
    }
    throw new ApiError(detail, response.status);
  }
  return (response.status === 204 ? undefined : await response.json()) as T;
}

export const tasksApi = {
  list: async ({
    q,
    tags,
    assignee,
    sort,
    status,
  }: { q?: string; tags?: string[]; assignee?: string; sort?: TaskSort; status?: TaskStatus } = {}): Promise<Task[]> =>
    fetch(searchUrl(q, tags, assignee, sort, status)).then((r) => handle<Task[]>(r)),

  create: (task: NewTask): Promise<Task> =>
    fetch(BASE, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(task),
    }).then((r) => handle<Task>(r)),

  update: async (id: string, edit: TaskEdit): Promise<Task> =>
    fetch(taskUrl(id), {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(edit),
    }).then((r) => handle<Task>(r)),

  updateStatus: async (id: string, status: TaskStatus): Promise<Task> =>
    fetch(taskUrl(id, 'status'), {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ status }),
    }).then((r) => handle<Task>(r)),

  updateDueDate: async (id: string, dueDate: string | null): Promise<Task> =>
    fetch(taskUrl(id, 'due-date'), {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ dueDate }),
    }).then((r) => handle<Task>(r)),

  setAssignee: async (id: string, assignee: string | null): Promise<Task> =>
    fetch(taskUrl(id, 'assignee'), {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ assignee }),
    }).then((r) => handle<Task>(r)),

  setTags: async (id: string, tags: string[]): Promise<Task> =>
    fetch(taskUrl(id, 'tags'), {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ tags }),
    }).then((r) => handle<Task>(r)),

  history: async (id: string): Promise<StatusHistoryEntry[]> =>
    fetch(taskUrl(id, 'history')).then((r) => handle<StatusHistoryEntry[]>(r)),

  remove: async (id: string): Promise<void> => fetch(taskUrl(id), { method: 'DELETE' }).then((r) => handle<void>(r)),
};
