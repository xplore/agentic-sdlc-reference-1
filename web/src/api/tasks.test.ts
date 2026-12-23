import { afterEach, describe, expect, it, vi } from 'vitest';
import { tasksApi, taskUrl } from './tasks';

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

describe('tasksApi with an invalid id', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('rejects without calling the server', async () => {
    const fetchMock = vi.fn();
    vi.stubGlobal('fetch', fetchMock);
    const bad = '../../actuator/env';

    await expect(tasksApi.updateStatus(bad, 'DONE')).rejects.toThrow('Invalid task id');
    await expect(tasksApi.updateDueDate(bad, null)).rejects.toThrow('Invalid task id');
    await expect(tasksApi.remove(bad)).rejects.toThrow('Invalid task id');
    expect(fetchMock).not.toHaveBeenCalled();
  });
});

describe('tasksApi.list', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('builds the URL, encoding q only when non-empty', async () => {
    const fetchMock = vi.fn().mockImplementation(() => Promise.resolve(new Response('[]')));
    vi.stubGlobal('fetch', fetchMock);

    await tasksApi.list();
    await tasksApi.list('');
    await tasksApi.list('a b&c%');

    expect(fetchMock).toHaveBeenNthCalledWith(1, '/api/tasks');
    expect(fetchMock).toHaveBeenNthCalledWith(2, '/api/tasks');
    expect(fetchMock).toHaveBeenNthCalledWith(3, '/api/tasks?q=a+b%26c%25');
  });
});
