import { afterEach, describe, expect, it, vi } from 'vitest';
import { searchUrl, tasksApi, taskUrl } from './tasks';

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

describe('tasksApi.setTags', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('setTagsSendsPutWithTagsBody', async () => {
    const fetchMock = vi.fn().mockResolvedValue(new Response('{"id":"x"}', { status: 200 }));
    vi.stubGlobal('fetch', fetchMock);
    await tasksApi.setTags(id, ['b', 'c']);
    expect(fetchMock).toHaveBeenCalledWith(`/api/tasks/${id}/tags`, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: '{"tags":["b","c"]}',
    });
  });
});

describe('historyUrl', () => {
  it('builds the history URL of a task', () => {
    expect(taskUrl(id, 'history')).toBe(`/api/tasks/${id}/history`);
  });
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
    await tasksApi.list({ q: '' });
    await tasksApi.list({ q: 'a b&c%' });

    expect(fetchMock).toHaveBeenNthCalledWith(1, '/api/tasks');
    expect(fetchMock).toHaveBeenNthCalledWith(2, '/api/tasks');
    expect(fetchMock).toHaveBeenNthCalledWith(3, '/api/tasks?q=a%20b%26c%25');
  });

  it('appends one encoded tag parameter per tag, after q', async () => {
    const fetchMock = vi.fn().mockImplementation(() => Promise.resolve(new Response('[]')));
    vi.stubGlobal('fetch', fetchMock);

    await tasksApi.list({ q: 'rep', tags: ['a,b', 'C d&'] });
    await tasksApi.list({ tags: ['x'] });

    expect(fetchMock).toHaveBeenNthCalledWith(1, '/api/tasks?q=rep&tag=a%2Cb&tag=C%20d%26');
    expect(fetchMock).toHaveBeenNthCalledWith(2, '/api/tasks?tag=x');
  });

  it('rejects an overlong query without calling the server', async () => {
    const fetchMock = vi.fn();
    vi.stubGlobal('fetch', fetchMock);

    await expect(tasksApi.list({ q: 'x'.repeat(101) })).rejects.toThrow('Invalid search text');
    expect(fetchMock).not.toHaveBeenCalled();
  });
});

describe('searchUrl', () => {
  it('returns the base URL for an empty or blank value', () => {
    expect(searchUrl()).toBe('/api/tasks');
    expect(searchUrl('')).toBe('/api/tasks');
    expect(searchUrl('   ')).toBe('/api/tasks');
  });

  it('adds status only for valid values', () => {
    for (const s of ['TODO', 'IN_PROGRESS', 'DONE'] as const) {
      expect(searchUrl(undefined, [], undefined, undefined, s)).toBe(`/api/tasks?status=${s}`);
    }
    expect(searchUrl('a', [], undefined, 'DUE_DATE', 'DONE')).toBe('/api/tasks?q=a&sort=DUE_DATE&status=DONE');
  });

  it('rejects an unknown status', () => {
    expect(() => searchUrl(undefined, [], undefined, undefined, 'ALL' as never)).toThrow('Invalid status filter');
    expect(() => searchUrl(undefined, [], undefined, undefined, 'x&y=1' as never)).toThrow('Invalid status filter');
  });

  it('trims and percent-encodes the text', () => {
    expect(searchUrl('  rep ort  ')).toBe('/api/tasks?q=rep%20ort');
    expect(searchUrl('a&b=c#d?e/../f')).toBe('/api/tasks?q=a%26b%3Dc%23d%3Fe%2F..%2Ff');
  });

  it('accepts exactly 100 characters after trimming and refuses 101', () => {
    expect(searchUrl(` ${'x'.repeat(100)} `)).toBe(`/api/tasks?q=${'x'.repeat(100)}`);
    expect(() => searchUrl('x'.repeat(101))).toThrow('Invalid search text');
  });

  it('counts emoji as one character each: 100 accepted, 101 refused', () => {
    expect(() => searchUrl('😀'.repeat(100))).not.toThrow();
    expect(() => searchUrl('😀'.repeat(101))).toThrow('Invalid search text');
  });

  it('refuses control characters', () => {
    expect(() => searchUrl('a\u0007b')).toThrow('Invalid search text');
    expect(() => searchUrl('a\nb')).toThrow('Invalid search text');
  });
});

describe('sort URLs', () => {
  it('adds sort only for DUE_DATE, after the other filters', () => {
    expect(searchUrl(undefined, [], undefined, 'DUE_DATE')).toBe('/api/tasks?sort=DUE_DATE');
    expect(searchUrl('x', ['t'], 'ana', 'DUE_DATE')).toBe('/api/tasks?q=x&tag=t&assignee=ana&sort=DUE_DATE');
    expect(searchUrl('x', [], undefined, undefined)).toBe('/api/tasks?q=x');
  });
});

describe('assignee URLs', () => {
  it('builds the assignee parameter, empty meaning unassigned', () => {
    expect(searchUrl(undefined, [], 'Ana S')).toBe('/api/tasks?assignee=Ana%20S');
    expect(searchUrl(undefined, [], '')).toBe('/api/tasks?assignee=');
    expect(searchUrl('x', ['t'], '50%_')).toBe('/api/tasks?q=x&tag=t&assignee=50%25_');
    expect(taskUrl(id, 'assignee')).toBe(`/api/tasks/${id}/assignee`);
  });

  it('accepts 40 characters and empty, refuses 41 and control characters', () => {
    expect(searchUrl(undefined, [], 'x'.repeat(40))).toBe(`/api/tasks?assignee=${'x'.repeat(40)}`);
    expect(searchUrl(undefined, [], '')).toBe('/api/tasks?assignee=');
    expect(() => searchUrl(undefined, [], 'x'.repeat(41))).toThrow('Invalid assignee filter');
    expect(() => searchUrl(undefined, [], 'a\u0007b')).toThrow('Invalid assignee filter');
  });

  it('refuses an invalid assignee filter without calling the server', async () => {
    const fetchMock = vi.fn();
    vi.stubGlobal('fetch', fetchMock);
    try {
      await expect(tasksApi.list({ assignee: 'x'.repeat(41) })).rejects.toThrow('Invalid assignee filter');
      expect(fetchMock).not.toHaveBeenCalled();
    } finally {
      vi.unstubAllGlobals();
    }
  });
});
