import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import App from './App';
import type { Task } from './api/tasks';

const ID_1 = '00000000-0000-4000-8000-000000000001';
const ID_2 = '00000000-0000-4000-8000-000000000002';

const task = (overrides: Partial<Task> = {}): Task => ({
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

const json = (body: unknown, status = 200) =>
  Promise.resolve(new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } }));

const isPut = (init?: RequestInit) => init?.method === 'PUT';
const putCalls = (fetchMock: ReturnType<typeof vi.fn>) =>
  fetchMock.mock.calls.filter(([, init]) => isPut(init as RequestInit | undefined));

describe('App edit', () => {
  const fetchMock = vi.fn();

  beforeEach(() => {
    vi.stubGlobal('fetch', fetchMock);
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    fetchMock.mockReset();
  });

  async function openEdit() {
    await userEvent.click(await screen.findByRole('button', { name: 'Edit "Write spec"' }));
  }

  it('saveSendsVersionFromWhenFormWasOpened', async () => {
    let listVersion = 1;
    fetchMock.mockImplementation((_url: string, init?: RequestInit) =>
      isPut(init)
        ? json(task({ title: 'Renamed', version: 2 }))
        : json(init?.method === 'POST' ? task({ id: ID_2, title: 'New' }) : [task({ version: listVersion })]),
    );
    render(<App />);
    await openEdit();
    // Another change is made while the form is open and the list is refetched (a filter change).
    listVersion = 5;
    await userEvent.type(screen.getByLabelText('Search tasks'), 'x');
    await vi.waitFor(() => expect(fetchMock).toHaveBeenCalledWith('/api/tasks?q=x'));

    await userEvent.clear(screen.getByLabelText('Edit title'));
    await userEvent.type(screen.getByLabelText('Edit title'), 'Renamed');
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));

    await vi.waitFor(() => expect(putCalls(fetchMock)).toHaveLength(1));
    const [url, init] = putCalls(fetchMock)[0] as [string, RequestInit];
    expect(url).toBe(`/api/tasks/${ID_1}`);
    expect(JSON.parse(init.body as string)).toEqual({ title: 'Renamed', description: '', version: 1 });
  });

  it('editWithoutSearchReplacesTaskInPlaceWithoutListRequest', async () => {
    fetchMock.mockImplementation((_url: string, init?: RequestInit) =>
      isPut(init) ? json(task({ title: 'Renamed', version: 1 })) : json([task()]),
    );
    render(<App />);
    await openEdit();
    await userEvent.clear(screen.getByLabelText('Edit title'));
    await userEvent.type(screen.getByLabelText('Edit title'), 'Renamed');
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));

    expect(await screen.findByText('Renamed')).toBeInTheDocument();
    expect(screen.queryByLabelText('Edit title')).not.toBeInTheDocument();
    expect(fetchMock).toHaveBeenCalledTimes(2); // initial list + PUT
  });

  it('editWithActiveSearchRefetchesList', async () => {
    fetchMock.mockImplementation((_url: string, init?: RequestInit) =>
      isPut(init) ? json(task({ title: 'Renamed', version: 1 })) : json([task()]),
    );
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.type(screen.getByLabelText('Search tasks'), 'spec');
    await vi.waitFor(() => expect(fetchMock).toHaveBeenCalledWith('/api/tasks?q=spec'));
    await openEdit();
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));

    await vi.waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(4)); // list, search, PUT, refetch
    expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=spec');
  });

  it('conflictKeepsTextAndShowsReloadButton', async () => {
    fetchMock.mockImplementation((_url: string, init?: RequestInit) =>
      isPut(init) ? json({ detail: 'The task was modified by someone else.' }, 409) : json([task()]),
    );
    render(<App />);
    await openEdit();
    await userEvent.type(screen.getByLabelText('Edit title'), '!');
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));

    expect(await screen.findByText('The task was modified by someone else.')).toBeInTheDocument();
    expect(screen.getByLabelText('Edit title')).toHaveValue('Write spec!');
    expect(screen.getByRole('button', { name: 'Reload' })).toBeInTheDocument();
  });

  it('conflictMakesNoListRequestUntilReloadPressed', async () => {
    fetchMock.mockImplementation((_url: string, init?: RequestInit) =>
      isPut(init) ? json({ detail: 'conflict' }, 409) : json([task()]),
    );
    render(<App />);
    await openEdit();
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    await screen.findByRole('button', { name: 'Reload' });

    expect(fetchMock).toHaveBeenCalledTimes(2); // initial list + PUT, nothing else
  });

  it('reloadAfterConflictRefetchesWithCurrentFiltersAndClosesForm', async () => {
    let putDone = false;
    fetchMock.mockImplementation((_url: string, init?: RequestInit) => {
      if (isPut(init)) {
        putDone = true;
        return json({ detail: 'conflict' }, 409);
      }
      return json([task({ title: putDone ? 'Latest' : 'Write spec', version: putDone ? 7 : 0 })]);
    });
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.type(screen.getByLabelText('Search tasks'), 'e');
    await vi.waitFor(() => expect(fetchMock).toHaveBeenCalledWith('/api/tasks?q=e'));
    await userEvent.click(screen.getByRole('button', { name: 'Edit "Write spec"' }));
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    await userEvent.click(await screen.findByRole('button', { name: 'Reload' }));

    expect(await screen.findByText('Latest')).toBeInTheDocument();
    expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=e');
    expect(screen.queryByLabelText('Edit title')).not.toBeInTheDocument();
  });

  it('refetchKeepsTypedTextInEditForm', async () => {
    fetchMock.mockImplementation(() => json([task({ version: 4 })]));
    render(<App />);
    await openEdit();
    await userEvent.type(screen.getByLabelText('Edit title'), ' typed');

    await userEvent.type(screen.getByLabelText('Search tasks'), 'w');
    await vi.waitFor(() => expect(fetchMock).toHaveBeenCalledWith('/api/tasks?q=w'));

    expect(screen.getByLabelText('Edit title')).toHaveValue('Write spec typed');
  });

  it('refetchWithoutTheTaskClosesEditForm', async () => {
    fetchMock.mockReturnValueOnce(json([task()])).mockReturnValueOnce(json([task({ id: ID_2, title: 'Different' })]));
    render(<App />);
    await openEdit();

    await userEvent.type(screen.getByLabelText('Search tasks'), 'd');

    expect(await screen.findByText('Different')).toBeInTheDocument();
    expect(screen.queryByLabelText('Edit title')).not.toBeInTheDocument();
  });
});
