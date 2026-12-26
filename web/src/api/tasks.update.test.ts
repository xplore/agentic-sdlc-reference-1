import { afterEach, describe, expect, it, vi } from 'vitest';
import { ApiError, tasksApi } from './tasks';

const id = '3f2b8c1e-9a4d-4e6f-8b2a-1c3d5e7f9a0b';

describe('tasksApi.update', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('updateSendsPutWithVersion', async () => {
    const fetchMock = vi.fn().mockResolvedValue(new Response('{}', { status: 200 }));
    vi.stubGlobal('fetch', fetchMock);

    await tasksApi.update(id, { title: 'T', description: 'D', version: 4 });

    expect(fetchMock).toHaveBeenCalledWith(`/api/tasks/${id}`, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ title: 'T', description: 'D', version: 4 }),
    });
  });

  it('rejects with an ApiError carrying the status', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response('{"detail":"Conflict!"}', { status: 409 })));

    const error = await tasksApi.update(id, { title: 'T', description: '', version: 1 }).catch((e: unknown) => e);

    expect(error).toBeInstanceOf(ApiError);
    expect((error as ApiError).status).toBe(409);
    expect((error as ApiError).message).toBe('Conflict!');
  });
});
