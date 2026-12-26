import type { Task } from './api/tasks';

// Task ids are UUIDs, as the API returns them; the client refuses anything else.
export const ID_1 = '00000000-0000-4000-8000-000000000001';
export const ID_2 = '00000000-0000-4000-8000-000000000002';
export const ID_9 = '00000000-0000-4000-8000-000000000009';

export const task = (overrides: Partial<Task> = {}): Task => ({
  id: ID_1,
  title: 'Write spec',
  description: null,
  status: 'TODO',
  dueDate: null,
  overdue: false,
  createdAt: '2026-01-01T00:00:00Z',
  updatedAt: '2026-01-01T00:00:00Z',
  tags: [],
  assignee: null,
  version: 0,
  ...overrides,
});

export const json = (body: unknown, status = 200) =>
  Promise.resolve(new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } }));
