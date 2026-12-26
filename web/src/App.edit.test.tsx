import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import App from './App';
import { ID_1, ID_2, json, task } from './test-helpers';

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
    fetchMock.mockImplementation((url: string, init?: RequestInit) => {
      if (isPut(init)) return json(task({ title: 'Renamed', version: 2 }));
      // The refetch carries a newer version and a second task, which makes its arrival visible.
      if (url === '/api/tasks?q=x') return json([task({ version: 5 }), task({ id: ID_2, title: 'Second' })]);
      return json([task({ version: 1 })]);
    });
    render(<App />);
    await openEdit();
    // Another change is made while the form is open and the list is refetched (a filter change).
    await userEvent.type(screen.getByLabelText('Search tasks'), 'x');
    expect(await screen.findByText('Second')).toBeInTheDocument();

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

  it('editWithActiveSearchShowsSavedTitleWhenRefetchFails', async () => {
    let putDone = false;
    fetchMock.mockImplementation((_url: string, init?: RequestInit) => {
      if (isPut(init)) {
        putDone = true;
        return json(task({ title: 'Renamed', version: 1 }));
      }
      return putDone ? json({ detail: 'Refetch failed' }, 500) : json([task()]);
    });
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.type(screen.getByLabelText('Search tasks'), 'spec');
    await vi.waitFor(() => expect(fetchMock).toHaveBeenCalledWith('/api/tasks?q=spec'));
    await openEdit();
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));

    expect(await screen.findByRole('alert')).toBeInTheDocument();
    expect(screen.getByText('Renamed')).toBeInTheDocument();
    expect(screen.queryByText('Write spec')).not.toBeInTheDocument();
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
    fetchMock.mockImplementation((url: string) =>
      json(
        url === '/api/tasks?q=w'
          ? [task({ version: 4 }), task({ id: ID_2, title: 'Second' })]
          : [task({ version: 4 })],
      ),
    );
    render(<App />);
    await openEdit();
    await userEvent.type(screen.getByLabelText('Edit title'), ' typed');

    await userEvent.type(screen.getByLabelText('Search tasks'), 'w');
    // The refetched list is on screen before the text is checked.
    expect(await screen.findByText('Second')).toBeInTheDocument();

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
