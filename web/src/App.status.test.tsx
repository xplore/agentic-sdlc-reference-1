import { render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import App from './App';
import { ID_1, ID_2, json, task } from './test-helpers';

const tagged = task({ tags: [{ id: 1, name: 'work', color: '#112233' }] });

// The other list filters and the sort, each with the request it makes while status DONE is chosen.
const otherFilters: [string, () => Promise<void>, string][] = [
  ['search', () => userEvent.type(screen.getByRole('searchbox'), 'x'), '/api/tasks?q=x&status=DONE'],
  ['tags', () => userEvent.click(screen.getByRole('button', { name: 'work' })), '/api/tasks?tag=work&status=DONE'],
  [
    'assignee',
    () => userEvent.type(screen.getByLabelText('Filter by assignee'), 'ana'),
    '/api/tasks?assignee=ana&status=DONE',
  ],
  [
    'sort',
    () => userEvent.selectOptions(screen.getByRole('combobox', { name: 'Sort by' }), 'DUE_DATE'),
    '/api/tasks?sort=DUE_DATE&status=DONE',
  ],
];

// A response the test answers itself, to hold a request in flight.
function deferred() {
  let resolve: (r: Response) => void = () => {};
  const promise = new Promise<Response>((r) => (resolve = r));
  return { promise, answer: (body: unknown, status = 200) => resolve(new Response(JSON.stringify(body), { status })) };
}

const isListRequest = ([url, init]: [string, RequestInit?]) => init === undefined && /^\/api\/tasks(\?|$)/.test(url);

const HIDDEN_BY_FILTERS = 'Created "Fresh". It is not shown, because it does not match the filters.';

describe('App status filter', () => {
  const fetchMock = vi.fn();
  const select = () => screen.getByRole('combobox', { name: 'Status' }) as HTMLSelectElement;
  const choose = (value: string) => userEvent.selectOptions(select(), value);
  const loaded = async () => {
    render(<App />);
    await screen.findByText('Write spec');
  };
  const addTask = async (title: string) => {
    await userEvent.type(screen.getByLabelText('Title'), title);
    await userEvent.click(screen.getByRole('button', { name: 'Add task' }));
  };

  beforeEach(() => {
    vi.stubGlobal('fetch', fetchMock);
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    fetchMock.mockReset();
  });

  it('first load sends no status', async () => {
    fetchMock.mockReturnValueOnce(json([task()]));
    render(<App />);
    await screen.findByText('Write spec');
    expect(fetchMock).toHaveBeenCalledWith('/api/tasks');
    expect(select().value).toBe('ALL');
  });

  it.each(['TODO', 'IN_PROGRESS', 'DONE'])('choosing %s requests it and shows the response', async (value) => {
    fetchMock.mockReturnValueOnce(json([task()])).mockReturnValueOnce(json([task({ title: 'Only this' })]));
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.selectOptions(select(), value);
    expect(await screen.findByText('Only this')).toBeInTheDocument();
    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(fetchMock).toHaveBeenLastCalledWith(`/api/tasks?status=${value}`);
  });

  it('keeps status with the sort, and the sort with the status', async () => {
    fetchMock.mockImplementation(() => json([task()]));
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.selectOptions(select(), 'DONE');
    await userEvent.selectOptions(screen.getByRole('combobox', { name: 'Sort by' }), 'DUE_DATE');
    await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?sort=DUE_DATE&status=DONE'));
    await userEvent.type(screen.getByRole('searchbox'), 'x');
    await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=x&sort=DUE_DATE&status=DONE'));
  });

  it('choosing all statuses drops the status', async () => {
    fetchMock.mockImplementation(() => json([task()]));
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.selectOptions(select(), 'DONE');
    await userEvent.selectOptions(select(), 'ALL');
    await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks'));
  });

  it('shows the status empty message', async () => {
    fetchMock.mockReturnValueOnce(json([task()])).mockReturnValueOnce(json([]));
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.selectOptions(select(), 'DONE');
    expect(await screen.findByText('No tasks have this status.')).toBeInTheDocument();
  });

  it('status failure shows the alert, keeps the list, reverts the select and can be retried', async () => {
    fetchMock
      .mockReturnValueOnce(json([task()]))
      .mockReturnValueOnce(json({ detail: 'boom' }, 500))
      .mockReturnValueOnce(json([task({ title: 'Done one' })]));
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.selectOptions(select(), 'DONE');
    expect(await screen.findByRole('alert')).toHaveTextContent('boom');
    expect(screen.getByText('Write spec')).toBeInTheDocument();
    expect(select().value).toBe('ALL');

    await userEvent.selectOptions(select(), 'DONE');
    expect(await screen.findByText('Done one')).toBeInTheDocument();
    expect(screen.queryByRole('alert')).toBeNull();
    expect(select().value).toBe('DONE');
  });

  it('create under a status filter refetches and announces a task that does not match', async () => {
    fetchMock.mockImplementation((_url: string, init?: RequestInit) =>
      init?.method === 'POST' ? json(task({ id: ID_2, title: 'Fresh' }), 201) : json([]),
    );
    render(<App />);
    await screen.findByText('No tasks yet. Add one above.');
    await userEvent.selectOptions(select(), 'DONE');
    await screen.findByText('No tasks have this status.');
    await userEvent.type(screen.getByLabelText('Title'), 'Fresh');
    await userEvent.click(screen.getByRole('button', { name: 'Add task' }));
    await waitFor(() =>
      expect(screen.getByRole('status')).toHaveTextContent(
        'Created "Fresh". It is not shown, because it does not match the filters.',
      ),
    );
    expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?status=DONE');
  });

  it('moving a task out of the filtered status removes it in place and announces it', async () => {
    fetchMock
      .mockReturnValueOnce(json([task()]))
      .mockReturnValueOnce(json([task()]))
      .mockReturnValueOnce(json(task({ status: 'IN_PROGRESS' })));
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.selectOptions(select(), 'TODO');
    await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(2));
    await userEvent.click(screen.getByRole('button', { name: 'Move "Write spec" to In progress' }));
    await screen.findByText('No tasks have this status.');
    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(screen.getByRole('status')).toHaveTextContent('Moved "Write spec" to In progress.');
    expect(screen.getByRole('status')).toHaveFocus();
  });

  it('a failed status change keeps the list and shows the error', async () => {
    fetchMock
      .mockReturnValueOnce(json([task()]))
      .mockReturnValueOnce(json([task()]))
      .mockReturnValueOnce(json({ detail: 'nope' }, 500));
    await loaded();
    await choose('TODO');
    await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(2));
    await userEvent.click(screen.getByRole('button', { name: 'Move "Write spec" to In progress' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('nope');
    expect(screen.getByText('Write spec')).toBeInTheDocument();
    expect(screen.getByRole('status')).toBeEmptyDOMElement();
    expect(select().value).toBe('TODO');
  });

  it.each(['TODO', 'IN_PROGRESS', 'DONE'] as const)(
    'a task that stays under %s is replaced without an announcement',
    async (chosen) => {
      fetchMock.mockImplementation((_url: string, init?: RequestInit) =>
        init?.method ? json(task({ status: chosen, title: 'Same' })) : json([task({ status: chosen })]),
      );
      await loaded();
      await choose(chosen);
      await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(2));
      await userEvent.click(screen.getByRole('button', { name: /^Move "Write spec" to/ }));
      await screen.findByText('Same');
      expect(screen.getByRole('status')).toBeEmptyDOMElement();
    },
  );

  it.each(otherFilters)('%s keeps the chosen status', async (_name, change, url) => {
    fetchMock.mockImplementation(() => json([tagged]));
    await loaded();
    await choose('DONE');
    await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?status=DONE'));
    await change();
    await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith(url));
  });

  it('a status change keeps the search, tag, assignee and sort', async () => {
    fetchMock.mockImplementation(() => json([tagged]));
    await loaded();
    await userEvent.type(screen.getByRole('searchbox'), 'spec');
    await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=spec'));
    await userEvent.click(screen.getByRole('button', { name: 'work' }));
    await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=spec&tag=work'));
    await userEvent.type(screen.getByLabelText('Filter by assignee'), 'ana');
    await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=spec&tag=work&assignee=ana'));
    await userEvent.selectOptions(screen.getByRole('combobox', { name: 'Sort by' }), 'DUE_DATE');
    await waitFor(() =>
      expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=spec&tag=work&assignee=ana&sort=DUE_DATE'),
    );
    await choose('DONE');
    await waitFor(() =>
      expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=spec&tag=work&assignee=ana&sort=DUE_DATE&status=DONE'),
    );
  });

  it('create under a tag filter announces a task the tag hides', async () => {
    fetchMock.mockImplementation((_url: string, init?: RequestInit) =>
      init?.method === 'POST' ? json(task({ id: ID_2, title: 'Fresh' }), 201) : json([tagged]),
    );
    await loaded();
    await userEvent.click(screen.getByRole('button', { name: 'work' }));
    await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?tag=work'));
    await addTask('Fresh');
    await waitFor(() => expect(screen.getByRole('status')).toHaveTextContent(HIDDEN_BY_FILTERS));
  });

  it('create whose refetch fails says the task was created and clears the form', async () => {
    fetchMock
      .mockReturnValueOnce(json([task()]))
      .mockReturnValueOnce(json([]))
      .mockReturnValueOnce(json(task({ id: ID_2, title: 'Fresh' }), 201))
      .mockReturnValueOnce(json({ detail: 'boom' }, 500));
    await loaded();
    await choose('DONE');
    await screen.findByText('No tasks have this status.');
    await addTask('Fresh');
    expect(await screen.findByRole('alert')).toHaveTextContent(
      'Your task was created, but the list could not be refreshed. Reason: boom',
    );
    expect(screen.getByLabelText('Title')).toHaveValue('');
  });

  it('a task replaced under all statuses is not announced', async () => {
    fetchMock.mockReturnValueOnce(json([task()])).mockReturnValueOnce(json(task({ title: 'Same' })));
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.click(screen.getByRole('button', { name: 'Move "Write spec" to In progress' }));
    await screen.findByText('Same');
    expect(screen.getByRole('status')).toBeEmptyDOMElement();
  });

  it('ignores a stale failure of an older status request', async () => {
    let failFirst: (r: Response) => void = () => {};
    fetchMock
      .mockReturnValueOnce(json([task()]))
      .mockReturnValueOnce(new Promise<Response>((resolve) => (failFirst = resolve)))
      .mockReturnValueOnce(json([task({ id: ID_1, title: 'Done one' })]));
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.selectOptions(select(), 'TODO');
    await userEvent.selectOptions(select(), 'DONE');
    expect(await screen.findByText('Done one')).toBeInTheDocument();
    failFirst(new Response('{}', { status: 500 }));
    await new Promise((r) => setTimeout(r, 10));
    expect(screen.queryByRole('alert')).toBeNull();
    expect(select().value).toBe('DONE');
  });

  it('a slower successful answer of an older request is ignored', async () => {
    const slow = deferred();
    fetchMock
      .mockReturnValueOnce(json([task()]))
      .mockReturnValueOnce(slow.promise)
      .mockReturnValueOnce(json([task({ title: 'Done one' })]));
    await loaded();
    await choose('TODO');
    await choose('DONE');
    await screen.findByText('Done one');
    slow.answer([task({ title: 'Old one' })]);
    await new Promise((r) => setTimeout(r, 10));
    expect(screen.queryByText('Old one')).toBeNull();
    expect(screen.getByText('Done one')).toBeInTheDocument();
    expect(select().value).toBe('DONE');
  });

  it('the select shows the new choice while its request is running', async () => {
    const pending = deferred();
    fetchMock.mockReturnValueOnce(json([task()])).mockReturnValueOnce(pending.promise);
    await loaded();
    await choose('DONE');
    expect(select().value).toBe('DONE');
    expect(screen.getByText('Write spec')).toBeInTheDocument();
    pending.answer([]);
    await screen.findByText('No tasks have this status.');
  });

  it.each(otherFilters)(
    'a failed %s request puts the select back on the status of the list on screen',
    async (_name, change) => {
      const pending = deferred();
      fetchMock
        .mockReturnValueOnce(json([tagged]))
        .mockReturnValueOnce(pending.promise)
        .mockImplementation(() => json({ detail: 'down' }, 500));
      await loaded();
      await choose('DONE');
      expect(select().value).toBe('DONE');
      await change();
      expect(await screen.findByRole('alert')).toHaveTextContent('down');
      expect(select().value).toBe('ALL');
    },
  );

  const mutationAnswer = (_url: string, init?: RequestInit) =>
    init?.method === 'DELETE' ? Promise.resolve(new Response(null, { status: 204 })) : json(task({ title: 'Changed' }));
  const mutations: [string, () => Promise<unknown>][] = [
    [
      'edit',
      async () => {
        await userEvent.click(screen.getByRole('button', { name: 'Edit "Write spec"' }));
        await userEvent.clear(screen.getByLabelText('Edit title'));
        await userEvent.type(screen.getByLabelText('Edit title'), 'Changed');
        await userEvent.click(screen.getByRole('button', { name: 'Save' }));
        return screen.findByText('Changed');
      },
    ],
    [
      'assignee',
      async () => {
        await userEvent.type(screen.getByLabelText('Assignee for "Write spec"'), 'Ana');
        await userEvent.tab();
        return screen.findByText('Changed');
      },
    ],
    [
      'due date',
      async () => {
        await userEvent.type(screen.getByLabelText('Due date for "Write spec"'), '2026-02-03');
        await userEvent.tab();
        return screen.findByText('Changed');
      },
    ],
    [
      'delete',
      async () => {
        await userEvent.click(screen.getByRole('button', { name: 'Delete "Write spec"' }));
        await userEvent.click(screen.getByRole('button', { name: 'Confirm delete' }));
        return waitFor(() => expect(screen.getByRole('status')).toHaveTextContent('Deleted "Write spec".'));
      },
    ],
  ];

  it.each(mutations)('%s under a status filter makes no extra list request', async (_name, mutate) => {
    fetchMock.mockImplementation((url: string, init?: RequestInit) =>
      init?.method ? mutationAnswer(url, init) : json([task()]),
    );
    await loaded();
    await choose('DONE');
    await waitFor(() => expect(fetchMock.mock.calls.filter(isListRequest)).toHaveLength(2));
    await mutate();
    expect(fetchMock.mock.calls.filter(isListRequest)).toHaveLength(2);
  });

  it('a failed status change reverts the select to the status of the list on screen', async () => {
    fetchMock
      .mockReturnValueOnce(json([task()]))
      .mockReturnValueOnce(json([task()]))
      .mockReturnValueOnce(json({ detail: 'search down' }, 500));
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.selectOptions(select(), 'DONE');
    await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(2));
    await userEvent.selectOptions(select(), 'TODO');
    await screen.findByRole('alert');
    expect(select().value).toBe('DONE');
  });

  describe('announcements', () => {
    const first = task({ id: ID_1, title: 'First' });
    const second = task({ id: ID_2, title: 'Second' });
    const status = () => screen.getByRole('status');
    const move = (title: string) =>
      userEvent.click(screen.getByRole('button', { name: `Move "${title}" to In progress` }));

    // Shows "Moved First" in the status area under the To do filter. Everything else stays in flight.
    async function announceFirstMoved() {
      const inFlight = deferred();
      fetchMock.mockImplementation((url: string, init?: RequestInit) => {
        if (!init?.method) return json([first, second]);
        if (url === `/api/tasks/${ID_1}/status`) return json({ ...first, status: 'IN_PROGRESS' });
        return inFlight.promise;
      });
      render(<App />);
      await screen.findByText('First');
      await choose('TODO');
      await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(2));
      await move('First');
      await waitFor(() => expect(status()).toHaveTextContent('Moved "First" to In progress.'));
    }

    it('a new announcement replaces the previous one', async () => {
      fetchMock.mockImplementation((url: string, init?: RequestInit) => {
        if (!init?.method) return json([first, second]);
        const moved = url.includes(ID_1) ? first : second;
        return json({ ...moved, status: 'IN_PROGRESS' });
      });
      render(<App />);
      await screen.findByText('First');
      await choose('TODO');
      await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(2));
      await move('First');
      await waitFor(() => expect(status()).toHaveTextContent('Moved "First" to In progress.'));
      await move('Second');
      await waitFor(() => expect(status()).toHaveTextContent('Moved "Second" to In progress.'));
      expect(status()).not.toHaveTextContent('First');
    });

    it.each([
      ['create', () => addTask('Fresh')],
      [
        'delete',
        async () => {
          await userEvent.click(screen.getByRole('button', { name: 'Delete "Second"' }));
          await userEvent.click(screen.getByRole('button', { name: 'Confirm delete' }));
        },
      ],
      ['status change', () => move('Second')],
    ])('starting a %s clears the announcement', async (_name, start) => {
      await announceFirstMoved();
      await start();
      expect(status()).toBeEmptyDOMElement();
    });
  });

  it('status survives Manage tags', async () => {
    fetchMock.mockImplementation(() => json([task()]));
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.selectOptions(select(), 'DONE');
    await userEvent.click(screen.getByRole('button', { name: 'Manage tags' }));
    fetchMock.mockImplementation((url: string) => (url === '/api/tags' ? json([]) : json([task()])));
    await userEvent.click(await screen.findByRole('button', { name: /back/i }));
    expect(select().value).toBe('DONE');
  });
});
