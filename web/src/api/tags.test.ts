import { afterEach, describe, expect, it, vi } from 'vitest';
import { ProblemError, tagsApi, tagUrl } from './tags';

const fetchMock = vi.fn();

describe('tagsApi', () => {
  afterEach(() => {
    vi.unstubAllGlobals();
    fetchMock.mockReset();
  });

  it('lists tags', async () => {
    vi.stubGlobal('fetch', fetchMock);
    fetchMock.mockResolvedValue(new Response('[]', { headers: { 'Content-Type': 'application/json' } }));
    await expect(tagsApi.list()).resolves.toEqual([]);
    expect(fetchMock).toHaveBeenCalledWith('/api/tags');
  });

  it('suggestRequestShape: encodes the prefix as a query parameter and passes the abort signal', async () => {
    vi.stubGlobal('fetch', fetchMock);
    fetchMock.mockResolvedValue(new Response('[]', { headers: { 'Content-Type': 'application/json' } }));
    const { signal } = new AbortController();
    await tagsApi.suggest('a&b %', signal);
    expect(fetchMock).toHaveBeenCalledWith('/api/tags?prefix=a%26b+%25', { signal });
  });

  it('renames with PUT and a JSON body', async () => {
    vi.stubGlobal('fetch', fetchMock);
    fetchMock.mockResolvedValue(
      new Response('{"id":3,"name":"x","taskCount":0}', { headers: { 'Content-Type': 'application/json' } }),
    );
    await tagsApi.rename(3, 'x');
    expect(fetchMock).toHaveBeenCalledWith('/api/tags/3', {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: '{"name":"x"}',
    });
  });

  it('changeColourRequestShape', async () => {
    vi.stubGlobal('fetch', fetchMock);
    fetchMock.mockResolvedValue(
      new Response('{"id":3,"name":"x","taskCount":0,"color":"teal"}', {
        headers: { 'Content-Type': 'application/json' },
      }),
    );
    await tagsApi.changeColor(3, 'teal');
    expect(fetchMock).toHaveBeenCalledWith('/api/tags/3/color', {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: '{"color":"teal"}',
    });
  });

  it('deletes with DELETE', async () => {
    vi.stubGlobal('fetch', fetchMock);
    fetchMock.mockResolvedValue(new Response(null, { status: 204 }));
    await tagsApi.remove(3);
    expect(fetchMock).toHaveBeenCalledWith('/api/tags/3', { method: 'DELETE' });
  });

  it('throws the problem detail as a ProblemError', async () => {
    vi.stubGlobal('fetch', fetchMock);
    fetchMock.mockResolvedValue(
      new Response('{"detail":"exists"}', { status: 409, headers: { 'Content-Type': 'application/problem+json' } }),
    );
    await expect(tagsApi.rename(1, 'x')).rejects.toBeInstanceOf(ProblemError);
  });

  it('throws a generic error for a non-problem failure', async () => {
    vi.stubGlobal('fetch', fetchMock);
    fetchMock.mockResolvedValue(new Response('<html>', { status: 502 }));
    const err = await tagsApi.remove(1).catch((e: unknown) => e);
    expect(err).toBeInstanceOf(Error);
    expect(err).not.toBeInstanceOf(ProblemError);
  });

  it.each([0, -1, 1.5, NaN])('refuses a bad id: %s', (bad) => {
    expect(() => tagUrl(bad)).toThrow('Invalid tag id');
  });
});
