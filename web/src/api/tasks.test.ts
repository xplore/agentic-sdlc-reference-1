import { describe, expect, it } from 'vitest';
import { taskUrl } from './tasks';

const id = '3f2b8c1e-9a4d-4e6f-8b2a-1c3d5e7f9a0b';

describe('taskUrl', () => {
  it('builds the URL of a task and of its actions', () => {
    expect(taskUrl(id)).toBe(`/api/tasks/${id}`);
    expect(taskUrl(id, 'status')).toBe(`/api/tasks/${id}/status`);
    expect(taskUrl(id, 'due-date')).toBe(`/api/tasks/${id}/due-date`);
  });

  it.each(['../../actuator/env', 'abc', `${id}/../x`, `${id}?admin=1`, ''])(
    'refuses an id that is not a UUID: %s',
    (bad) => {
      expect(() => taskUrl(bad)).toThrow('Invalid task id');
    },
  );
});
