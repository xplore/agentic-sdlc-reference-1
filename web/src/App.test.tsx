import { act, render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import App from './App';
import type { Task } from './api/tasks';
import { ID_1, ID_2, ID_9, json, task } from './test-helpers';

describe('App', () => {
  const fetchMock = vi.fn();

  beforeEach(() => {
    vi.stubGlobal('fetch', fetchMock);
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    fetchMock.mockReset();
  });

  it('lists tasks from the API', async () => {
    fetchMock.mockReturnValueOnce(json([task()]));
    render(<App />);
    expect(await screen.findByText('Write spec')).toBeInTheDocument();
  });

  it('reloadKeepsPendingTagTextAndAlert', async () => {
    fetchMock.mockImplementation((url: string) => json(url.startsWith('/api/tags') ? [] : [task()]));
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.type(screen.getByLabelText('Title'), 'New one');
    await userEvent.type(screen.getByRole('combobox', { name: 'Tags' }), 'urgent');
    await userEvent.click(screen.getByRole('button', { name: 'Add task' }));
    expect(screen.getByRole('alert')).toHaveTextContent('Press Enter to add "urgent"');

    await userEvent.selectOptions(screen.getByRole('combobox', { name: 'Sort by' }), 'DUE_DATE');
    await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?sort=DUE_DATE'));

    expect(screen.getByRole('combobox', { name: 'Tags' })).toHaveValue('urgent');
    expect(screen.getByRole('alert')).toHaveTextContent('Press Enter to add "urgent"');
  });

  it('choosing due date refetches with sort and filters', async () => {
    fetchMock
      .mockReturnValueOnce(json([task()]))
      .mockReturnValueOnce(json([task({ id: ID_2, title: 'Urgent', dueDate: '2026-12-01' }), task()]));
    render(<App />);
    await screen.findByText('Write spec');

    await userEvent.selectOptions(screen.getByRole('combobox', { name: 'Sort by' }), 'DUE_DATE');

    expect(await screen.findByText('Urgent')).toBeInTheDocument();
    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?sort=DUE_DATE');
    const titles = screen.getAllByRole('listitem').map((li) => li.textContent ?? '');
    expect(titles[0]).toContain('Urgent');
  });

  it('keeps sort on search, tag, assignee and create', async () => {
    const tagged = task({ tags: [{ id: 1, name: 'work', color: '#112233' }] });
    fetchMock.mockImplementation((_url: string, init?: RequestInit) =>
      init?.method === 'POST' ? json(task({ id: ID_2, title: 'Ship it' }), 201) : json([tagged]),
    );
    render(<App />);
    await screen.findByText('Write spec');
    await userEvent.selectOptions(screen.getByRole('combobox', { name: 'Sort by' }), 'DUE_DATE');
    await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?sort=DUE_DATE'));

    await userEvent.type(screen.getByRole('searchbox'), 'spec');
    await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=spec&sort=DUE_DATE'));

    await userEvent.click(screen.getByRole('button', { name: 'work' }));
    await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=spec&tag=work&sort=DUE_DATE'));

    await userEvent.type(screen.getByLabelText('Filter by assignee'), 'ana');
    await waitFor(() =>
      expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=spec&tag=work&assignee=ana&sort=DUE_DATE'),
    );

    const callsBeforeCreate = fetchMock.mock.calls.length;
    await userEvent.type(screen.getByLabelText('Title'), 'Ship it');
    await userEvent.click(screen.getByRole('button', { name: 'Add task' }));
    // The create step must make a new list request after the POST, not just reuse the last URL.
    await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(callsBeforeCreate + 2));
    const [postUrl, postInit] = fetchMock.mock.calls[callsBeforeCreate];
    expect(postUrl).toBe('/api/tasks');
    expect(postInit).toMatchObject({ method: 'POST' });
    expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=spec&tag=work&assignee=ana&sort=DUE_DATE');
  });

  describe('changing a due date', () => {
    const dated = (id: string, title: string, dueDate: string | null) => task({ id, title, dueDate });
    const titles = () => screen.getAllByRole('listitem').map((li) => li.textContent ?? '');

    it('refetches in server order after changing a due date while sorted', async () => {
      fetchMock
        .mockReturnValueOnce(json([dated(ID_1, 'Alpha', '2026-12-01'), dated(ID_2, 'Beta', '2026-12-05')]))
        .mockReturnValueOnce(json([dated(ID_1, 'Alpha', '2026-12-01'), dated(ID_2, 'Beta', '2026-12-05')]))
        .mockReturnValueOnce(json(dated(ID_1, 'Alpha', '2026-12-10')))
        .mockReturnValueOnce(json([dated(ID_2, 'Beta', '2026-12-05'), dated(ID_1, 'Alpha', '2026-12-10')]));
      render(<App />);
      await screen.findByText('Alpha');
      await userEvent.selectOptions(screen.getByRole('combobox', { name: 'Sort by' }), 'DUE_DATE');
      await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(2));

      const input = screen.getByLabelText(/^due date for "alpha"/i);
      await userEvent.clear(input);
      await userEvent.type(input, '2026-12-10');
      await userEvent.tab();

      await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(4));
      expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?sort=DUE_DATE');
      await waitFor(() => {
        const [first, second] = titles();
        expect(first).toContain('Beta');
        expect(second).toContain('Alpha');
      });
    });

    it('refetches in server order after removing a due date while sorted', async () => {
      fetchMock
        .mockReturnValueOnce(json([dated(ID_1, 'Alpha', '2026-12-01'), dated(ID_2, 'Beta', '2026-12-05')]))
        .mockReturnValueOnce(json([dated(ID_1, 'Alpha', '2026-12-01'), dated(ID_2, 'Beta', '2026-12-05')]))
        .mockReturnValueOnce(json(dated(ID_1, 'Alpha', null)))
        .mockReturnValueOnce(json([dated(ID_2, 'Beta', '2026-12-05'), dated(ID_1, 'Alpha', null)]));
      render(<App />);
      await screen.findByText('Alpha');
      await userEvent.selectOptions(screen.getByRole('combobox', { name: 'Sort by' }), 'DUE_DATE');
      await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(2));

      await userEvent.click(screen.getByRole('button', { name: /clear due date for "alpha"/i }));

      await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(4));
      expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?sort=DUE_DATE');
      await waitFor(() => {
        const [first, second] = titles();
        expect(first).toContain('Beta');
        expect(second).toContain('Alpha');
      });
    });

    it('does not refetch after changing a due date with newest first', async () => {
      fetchMock
        .mockReturnValueOnce(json([dated(ID_1, 'Alpha', '2026-12-01')]))
        .mockReturnValueOnce(json(dated(ID_1, 'Alpha', '2026-12-10')));
      render(<App />);
      const input = await screen.findByLabelText(/^due date for "alpha"/i);

      await userEvent.clear(input);
      await userEvent.type(input, '2026-12-10');
      await userEvent.tab();

      await waitFor(() =>
        expect(fetchMock).toHaveBeenLastCalledWith(
          `/api/tasks/${ID_1}/due-date`,
          expect.objectContaining({ method: 'PUT' }),
        ),
      );
      expect(fetchMock).toHaveBeenCalledTimes(2);
    });
  });

  it('newest first sends no sort', async () => {
    fetchMock.mockImplementation(() => json([task()]));
    render(<App />);
    await screen.findByText('Write spec');
    const select = screen.getByRole('combobox', { name: 'Sort by' });
    await userEvent.selectOptions(select, 'DUE_DATE');
    await userEvent.selectOptions(select, 'NEWEST');

    await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(3));
    expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks');
  });

  it('shows error and keeps list when sorting fails', async () => {
    fetchMock.mockReturnValueOnce(json([task()])).mockReturnValueOnce(json({ detail: 'Sort failed' }, 500));
    render(<App />);
    await screen.findByText('Write spec');

    await userEvent.selectOptions(screen.getByRole('combobox', { name: 'Sort by' }), 'DUE_DATE');

    expect(await screen.findByRole('alert')).toHaveTextContent('Sort failed');
    expect(screen.getByText('Write spec')).toBeInTheDocument();
  });

  it('shows an empty state', async () => {
    fetchMock.mockReturnValueOnce(json([]));
    render(<App />);
    expect(await screen.findByText(/no tasks yet/i)).toBeInTheDocument();
  });

  it('creates a task', async () => {
    fetchMock.mockReturnValueOnce(json([])).mockReturnValueOnce(json(task({ id: ID_2, title: 'Ship it' }), 201));
    render(<App />);
    await screen.findByText(/no tasks yet/i);

    await userEvent.type(screen.getByLabelText('Title'), 'Ship it');
    await userEvent.click(screen.getByRole('button', { name: 'Add task' }));

    expect(await screen.findByText('Ship it')).toBeInTheDocument();
    expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks', expect.objectContaining({ method: 'POST' }));
  });

  it('advances task status', async () => {
    fetchMock.mockReturnValueOnce(json([task()])).mockReturnValueOnce(json(task({ status: 'IN_PROGRESS' })));
    render(<App />);
    await userEvent.click(await screen.findByRole('button', { name: /move "write spec" to in progress/i }));
    expect(await screen.findByRole('button', { name: /move "write spec" to done/i })).toBeInTheDocument();
  });

  it('deletes a task', async () => {
    fetchMock
      .mockReturnValueOnce(json([task()]))
      .mockReturnValueOnce(Promise.resolve(new Response(null, { status: 204 })));
    render(<App />);
    await userEvent.click(await screen.findByRole('button', { name: /delete "write spec"/i }));
    await userEvent.click(screen.getByRole('button', { name: 'Confirm delete' }));
    await waitFor(() => expect(screen.queryByText('Write spec')).not.toBeInTheDocument());
  });

  it('shows API errors', async () => {
    fetchMock.mockReturnValueOnce(json({ detail: 'Database unavailable' }, 503));
    render(<App />);
    expect(await screen.findByRole('alert')).toHaveTextContent('Database unavailable');
  });

  it('highlights overdue tasks and shows the due date', async () => {
    fetchMock.mockReturnValueOnce(json([task({ dueDate: '2026-06-14', overdue: true })]));
    render(<App />);
    expect(await screen.findByText('Overdue')).toBeInTheDocument();
    expect(screen.getByText(/2026-06-14/, { selector: '.due-date' })).toBeInTheDocument();
    expect(screen.getByRole('listitem')).toHaveClass('overdue');
  });

  it('renders tasks without a due date as before', async () => {
    fetchMock.mockReturnValueOnce(json([task()]));
    render(<App />);
    await screen.findByText('Write spec');
    expect(screen.queryByText('Overdue')).not.toBeInTheDocument();
    expect(screen.getByRole('listitem')).not.toHaveClass('overdue');
  });

  it('sends the chosen due date when creating', async () => {
    fetchMock.mockReturnValueOnce(json([])).mockReturnValueOnce(json(task({ dueDate: '2026-12-31' }), 201));
    render(<App />);
    await screen.findByText(/no tasks yet/i);

    await userEvent.type(screen.getByLabelText('Title'), 'Ship it');
    await userEvent.type(screen.getByLabelText('Due date'), '2026-12-31');
    await userEvent.click(screen.getByRole('button', { name: 'Add task' }));

    await screen.findByText(/2026-12-31/, { selector: '.due-date' });
    const [, init] = fetchMock.mock.calls.at(-1)!;
    expect(JSON.parse(init.body as string)).toMatchObject({ title: 'Ship it', dueDate: '2026-12-31' });
  });

  it('changes and clears a due date via the API', async () => {
    fetchMock
      .mockReturnValueOnce(json([task({ dueDate: '2026-06-14', overdue: true })]))
      .mockReturnValueOnce(json(task({ dueDate: '2026-07-01' })))
      .mockReturnValueOnce(json(task()));
    render(<App />);
    const input = await screen.findByLabelText(/^due date for "write spec"/i);

    await userEvent.clear(input);
    await userEvent.type(input, '2026-07-01');
    // nothing is saved while editing
    expect(fetchMock).toHaveBeenCalledTimes(1);
    await userEvent.tab();
    await waitFor(() =>
      expect(fetchMock).toHaveBeenCalledWith(`/api/tasks/${ID_1}/due-date`, expect.objectContaining({ method: 'PUT' })),
    );
    const [, init] = fetchMock.mock.calls.at(-1)!;
    expect(JSON.parse(init.body as string)).toEqual({ dueDate: '2026-07-01' });

    await userEvent.click(await screen.findByRole('button', { name: /clear due date for "write spec"/i }));
    await waitFor(() => {
      const last = fetchMock.mock.calls.at(-1)!;
      expect(JSON.parse(last[1].body as string)).toEqual({ dueDate: null });
    });
  });

  it('does not clear the due date when the field is emptied and blurred', async () => {
    fetchMock.mockReturnValueOnce(json([task({ dueDate: '2026-06-14' })]));
    render(<App />);
    const input = await screen.findByLabelText(/^due date for "write spec"/i);

    await userEvent.clear(input);
    await userEvent.tab();

    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(input).toHaveValue('2026-06-14');
  });

  const deferred = () => {
    let resolve!: (r: Response) => void;
    const promise = new Promise<Response>((r) => (resolve = r));
    return { promise, resolve };
  };
  const response = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

  const submitWhileLoading = async () => {
    await userEvent.type(screen.getByLabelText('Title'), 'Race');
    await userEvent.click(screen.getByRole('button', { name: 'Add task' }));
  };

  // The form clears its title only after the create request has resolved and been handled.
  const createSettled = () => waitFor(() => expect(screen.getByLabelText('Title')).toHaveValue(''));

  it('shows a created task once when the list already contains it', async () => {
    const list = deferred();
    const create = deferred();
    fetchMock.mockReturnValueOnce(list.promise).mockReturnValueOnce(create.promise);
    render(<App />);
    await submitWhileLoading();

    const created = task({ id: ID_9, title: 'Race' });
    list.resolve(response([created]));
    await screen.findByText('Race');
    create.resolve(response(created, 201));

    await createSettled();
    expect(screen.getAllByText('Race')).toHaveLength(1);
  });

  it('shows a created task once when the list resolves after the create', async () => {
    const list = deferred();
    const create = deferred();
    fetchMock.mockReturnValueOnce(list.promise).mockReturnValueOnce(create.promise);
    render(<App />);
    await submitWhileLoading();

    const created = task({ id: ID_9, title: 'Race' });
    create.resolve(response(created, 201));
    await createSettled();
    list.resolve(response([created]));

    // The created task is already on screen, so wait for the list merge itself before asserting.
    await waitFor(() => expect(screen.queryByText('Loading…')).not.toBeInTheDocument());
    expect(screen.getAllByText('Race')).toHaveLength(1);
  });

  describe('search', () => {
    const type = (text: string) => userEvent.type(screen.getByLabelText('Search tasks'), text);
    const advance = (ms: number) => act(() => vi.advanceTimersByTimeAsync(ms));

    const setup = async (initial: Task[] = [task()]) => {
      vi.useFakeTimers({ shouldAdvanceTime: true });
      fetchMock.mockReturnValueOnce(json(initial));
      render(<App />);
      await screen.findByLabelText('Search tasks');
      await waitFor(() => expect(screen.queryByText('Loading…')).not.toBeInTheDocument());
    };

    afterEach(() => vi.useRealTimers());

    it('debounces search into one request', async () => {
      await setup();
      fetchMock.mockReturnValueOnce(json([]));
      await type('rep');
      expect(fetchMock).toHaveBeenCalledTimes(1);
      await advance(300);
      await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(2));
      expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=rep');
    });

    it('does not refetch when trimmed value is unchanged', async () => {
      await setup();
      fetchMock.mockReturnValueOnce(json([]));
      await type('rep');
      await advance(300);
      await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(2));
      await type('  ');
      await advance(500);
      expect(fetchMock).toHaveBeenCalledTimes(2);
    });

    it('clearing search reloads all', async () => {
      await setup();
      fetchMock.mockReturnValueOnce(json([])).mockReturnValueOnce(json([task()]));
      await type('zzz');
      await advance(300);
      await screen.findByText('No tasks match your search.');
      await userEvent.clear(screen.getByLabelText('Search tasks'));
      await advance(300);
      expect(await screen.findByText('Write spec')).toBeInTheDocument();
      expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks');
    });

    it('shows no-match message', async () => {
      await setup();
      fetchMock.mockReturnValueOnce(json([]));
      await type('zzz');
      await advance(300);
      expect(await screen.findByText('No tasks match your search.')).toBeInTheDocument();
      expect(screen.queryByText(/no tasks yet/i)).not.toBeInTheDocument();
    });

    it('ignores a slow initial load that resolves after a search response', async () => {
      vi.useFakeTimers({ shouldAdvanceTime: true });
      const initial = deferred();
      fetchMock.mockReturnValueOnce(initial.promise).mockReturnValueOnce(json([task({ title: 'Report' })]));
      render(<App />);

      await type('rep');
      await advance(300);
      await screen.findByText('Report');

      initial.resolve(response([task({ title: 'Report' }), task({ id: ID_2, title: 'Book flights' })]));
      await act(() => initial.promise.then(() => undefined));
      await advance(50);

      expect(screen.getByText('Report')).toBeInTheDocument();
      expect(screen.queryByText('Book flights')).not.toBeInTheDocument();
    });

    it('applies only the newest response when a create refetch is overtaken by a search', async () => {
      await setup();
      fetchMock.mockReturnValueOnce(json([task({ title: 'Report' })]));
      await type('rep');
      await advance(300);
      await screen.findByText('Report');

      const refetch = deferred();
      fetchMock
        .mockReturnValueOnce(json(task({ id: ID_2, title: 'Other' }), 201))
        .mockReturnValueOnce(refetch.promise)
        .mockReturnValueOnce(json([task({ id: ID_9, title: 'Reports 2' })]));
      await userEvent.type(screen.getByLabelText('Title'), 'Other');
      await userEvent.click(screen.getByRole('button', { name: 'Add task' }));
      await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(4));

      await type('s');
      await advance(300);
      await screen.findByText('Reports 2');

      refetch.resolve(response([task({ title: 'Report' })]));
      await advance(50);
      expect(screen.getByText('Reports 2')).toBeInTheDocument();
      expect(screen.queryByText('Report')).not.toBeInTheDocument();
    });

    it('refetches after create while searching', async () => {
      await setup();
      fetchMock.mockReturnValueOnce(json([task({ title: 'Report' })]));
      await type('rep');
      await advance(300);
      await screen.findByText('Report');

      fetchMock
        .mockReturnValueOnce(json(task({ id: ID_2, title: 'Other' }), 201))
        .mockReturnValueOnce(json([task({ title: 'Report' })]));
      await userEvent.type(screen.getByLabelText('Title'), 'Other');
      await userEvent.click(screen.getByRole('button', { name: 'Add task' }));

      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=rep'));
      expect(screen.queryByText('Other')).not.toBeInTheDocument();
    });
  });

  describe('tag filter', () => {
    afterEach(() => vi.useRealTimers());

    const tagged = (name: string, id = ID_1) =>
      task({ id, title: `T ${name}`, tags: [{ id: 1, name, color: 'blue' }] });

    it('clicking a tag filters, second tag adds, clicking active tag removes', async () => {
      fetchMock
        .mockReturnValueOnce(json([tagged('a'), tagged('b', ID_2)]))
        .mockReturnValueOnce(json([tagged('a')]))
        .mockReturnValueOnce(json([tagged('a'), tagged('b', ID_2)]))
        .mockReturnValueOnce(json([tagged('b', ID_2)]));
      render(<App />);
      await userEvent.click(await screen.findByRole('button', { name: 'a' }));
      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?tag=a'));
      expect(await screen.findByRole('group', { name: 'Tag filter' })).toBeInTheDocument();
      expect(screen.queryByText('T b')).not.toBeInTheDocument();

      await userEvent.click(screen.getByRole('button', { name: 'a' }));
      expect(fetchMock).toHaveBeenCalledTimes(3);
      expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks');
    });

    it('adds a second tag with OR and removes an active one', async () => {
      const both = task({
        tags: [
          { id: 1, name: 'a', color: 'blue' },
          { id: 2, name: 'b', color: 'green' },
        ],
      });
      fetchMock
        .mockReturnValueOnce(json([both]))
        .mockReturnValueOnce(json([both]))
        .mockReturnValueOnce(json([both]))
        .mockReturnValueOnce(json([both]));
      render(<App />);
      await userEvent.click(await screen.findByRole('button', { name: 'a' }));
      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?tag=a'));
      await userEvent.click(screen.getByRole('button', { name: 'b' }));
      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?tag=a&tag=b'));
      await userEvent.click(screen.getByRole('button', { name: 'a' }));
      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?tag=b'));
    });

    it('clear tag filter reloads keeping search text', async () => {
      vi.useFakeTimers({ shouldAdvanceTime: true });
      fetchMock
        .mockReturnValueOnce(json([tagged('a')]))
        .mockReturnValueOnce(json([tagged('a')]))
        .mockReturnValueOnce(json([tagged('a')]))
        .mockReturnValueOnce(json([tagged('a')]));
      render(<App />);
      await userEvent.click(await screen.findByRole('button', { name: 'a' }));
      await screen.findByRole('group', { name: 'Tag filter' });
      await userEvent.type(screen.getByLabelText('Search tasks'), 'rep');
      await act(() => vi.advanceTimersByTimeAsync(300));
      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=rep&tag=a'));
      await userEvent.click(screen.getByRole('button', { name: 'Clear tag filter' }));
      await waitFor(() => expect(screen.queryByRole('group', { name: 'Tag filter' })).not.toBeInTheDocument());
      expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=rep');
    });

    it('refetches with q and tags when search text changes', async () => {
      vi.useFakeTimers({ shouldAdvanceTime: true });
      fetchMock
        .mockReturnValueOnce(json([tagged('a')]))
        .mockReturnValueOnce(json([tagged('a')]))
        .mockReturnValueOnce(json([tagged('a')]));
      render(<App />);
      await userEvent.click(await screen.findByRole('button', { name: 'a' }));
      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?tag=a'));
      await userEvent.type(screen.getByLabelText('Search tasks'), 'rep');
      await act(() => vi.advanceTimersByTimeAsync(300));
      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=rep&tag=a'));
    });

    it('shows no-tag-match message and keeps the filter bar', async () => {
      fetchMock.mockReturnValueOnce(json([tagged('a')])).mockReturnValueOnce(json([]));
      render(<App />);
      await userEvent.click(await screen.findByRole('button', { name: 'a' }));
      expect(await screen.findByText('No tasks have the selected tags.')).toBeInTheDocument();
      expect(screen.getByRole('button', { name: 'Clear tag filter' })).toBeInTheDocument();
    });

    it('refetches with tags after create', async () => {
      fetchMock
        .mockReturnValueOnce(json([tagged('a')]))
        .mockReturnValueOnce(json([tagged('a')]))
        .mockReturnValueOnce(json(task({ id: ID_9, title: 'New' }), 201))
        .mockReturnValueOnce(json([tagged('a')]));
      render(<App />);
      await userEvent.click(await screen.findByRole('button', { name: 'a' }));
      await screen.findByRole('group', { name: 'Tag filter' });
      await userEvent.type(screen.getByLabelText('Title'), 'New');
      await userEvent.click(screen.getByRole('button', { name: 'Add task' }));
      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?tag=a'));
      expect(screen.queryByText('New')).not.toBeInTheDocument();
    });
  });
  describe('manage tags', () => {
    const tagged = (name: string) => task({ title: `T ${name}`, tags: [{ id: 1, name, color: 'blue' }] });
    const noContent = () => Promise.resolve(new Response(null, { status: 204 }));

    it('activeFilterFollowsRenamedTag', async () => {
      fetchMock
        .mockReturnValueOnce(json([tagged('a')]))
        .mockReturnValueOnce(json([tagged('a')])) // filter by a
        .mockReturnValueOnce(json([{ id: 1, name: 'a', taskCount: 1 }]))
        .mockReturnValueOnce(json({ id: 1, name: 'Server', taskCount: 1 }))
        .mockReturnValueOnce(json([tagged('Server')]));
      render(<App />);
      await userEvent.click(await screen.findByRole('button', { name: 'a' }));
      await screen.findByRole('group', { name: 'Tag filter' });
      await userEvent.click(screen.getByRole('button', { name: 'Manage tags' }));
      await userEvent.click(await screen.findByRole('button', { name: 'Rename a' }));
      const input = screen.getByLabelText('New name for a');
      await userEvent.clear(input);
      await userEvent.type(input, 'Server');
      await userEvent.click(screen.getByRole('button', { name: 'Save' }));
      await screen.findByText('Server');
      await userEvent.click(screen.getByRole('button', { name: 'Back to tasks' }));

      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?tag=Server'));
      expect(await screen.findByText('T Server')).toBeInTheDocument();
    });

    it('activeFilterDroppedWhenTagDeleted', async () => {
      fetchMock
        .mockReturnValueOnce(json([tagged('a')]))
        .mockReturnValueOnce(json([tagged('a')]))
        .mockReturnValueOnce(json([{ id: 1, name: 'a', taskCount: 1 }]))
        .mockReturnValueOnce(noContent())
        .mockReturnValueOnce(json([task({ title: 'Untagged' })]));
      render(<App />);
      await userEvent.click(await screen.findByRole('button', { name: 'a' }));
      await screen.findByRole('group', { name: 'Tag filter' });
      await userEvent.click(screen.getByRole('button', { name: 'Manage tags' }));
      await userEvent.click(await screen.findByRole('button', { name: 'Delete a' }));
      await userEvent.click(screen.getByRole('button', { name: 'Confirm delete' }));
      await screen.findByText('No tags yet.');
      await userEvent.click(screen.getByRole('button', { name: 'Back to tasks' }));

      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks'));
      expect(await screen.findByText('Untagged')).toBeInTheDocument();
      expect(screen.queryByRole('group', { name: 'Tag filter' })).not.toBeInTheDocument();
    });

    it('refetchesTasksAfterColourChange', async () => {
      fetchMock
        .mockReturnValueOnce(json([tagged('a')]))
        .mockReturnValueOnce(json([{ id: 1, name: 'a', taskCount: 1, color: 'blue' }]))
        .mockReturnValueOnce(json({ id: 1, name: 'a', taskCount: 1, color: 'teal' }))
        .mockReturnValueOnce(json([task({ title: 'T a', tags: [{ id: 1, name: 'a', color: 'teal' }] })]));
      render(<App />);
      await screen.findByText('T a');
      await userEvent.click(screen.getByRole('button', { name: 'Manage tags' }));
      const group = await screen.findByRole('group', { name: 'Colour for a' });
      await userEvent.click(within(group).getByRole('button', { name: 'Teal' }));
      await waitFor(() =>
        expect(within(group).getByRole('button', { name: 'Teal' })).toHaveAttribute('aria-pressed', 'true'),
      );
      await userEvent.click(screen.getByRole('button', { name: 'Back to tasks' }));

      await waitFor(() =>
        expect(screen.getByRole('button', { name: 'a' })).toHaveStyle({ backgroundColor: '#0F766E' }),
      );
      expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks');
    });

    it('refetchesTasksAfterManagingTags', async () => {
      fetchMock
        .mockReturnValueOnce(json([tagged('a')]))
        .mockReturnValueOnce(json([{ id: 1, name: 'a', taskCount: 1 }]))
        .mockReturnValueOnce(json({ id: 1, name: 'b', taskCount: 1 }))
        .mockReturnValueOnce(json([tagged('b')]));
      render(<App />);
      await screen.findByText('T a');
      await userEvent.click(screen.getByRole('button', { name: 'Manage tags' }));
      await userEvent.click(await screen.findByRole('button', { name: 'Rename a' }));
      const input = screen.getByLabelText('New name for a');
      await userEvent.clear(input);
      await userEvent.type(input, 'b');
      await userEvent.click(screen.getByRole('button', { name: 'Save' }));
      await screen.findByText('b');
      await userEvent.click(screen.getByRole('button', { name: 'Back to tasks' }));

      expect(await screen.findByText('T b')).toBeInTheDocument();
      expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks');
    });
  });
  describe('assignee', () => {
    it('filters by assignee', async () => {
      fetchMock.mockReturnValueOnce(json([task()])).mockReturnValueOnce(json([task({ assignee: 'Ana' })]));
      render(<App />);
      await screen.findByText('Write spec');
      await userEvent.type(screen.getByLabelText('Filter by assignee'), 'Ana');
      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?assignee=Ana'));
      expect(await screen.findByText('Assigned to Ana')).toBeInTheDocument();
    });

    it('unassigned toggle', async () => {
      fetchMock
        .mockReturnValueOnce(json([task()]))
        .mockReturnValueOnce(json([task()]))
        .mockReturnValueOnce(json([task()]));
      render(<App />);
      await screen.findByText('Write spec');
      await userEvent.type(screen.getByLabelText('Filter by assignee'), 'Ana');
      await userEvent.click(screen.getByLabelText('Unassigned'));
      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?assignee='));
      const input = screen.getByLabelText('Filter by assignee');
      expect(input).toBeDisabled();
      expect(input).toHaveValue('');
      await userEvent.click(screen.getByLabelText('Unassigned'));
      expect(input).toBeEnabled();
      expect(input).toHaveValue('');
      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks'));
    });

    it('no assignee match message', async () => {
      fetchMock.mockReturnValueOnce(json([task()])).mockReturnValueOnce(json([]));
      render(<App />);
      await screen.findByText('Write spec');
      await userEvent.type(screen.getByLabelText('Filter by assignee'), 'Zed');
      expect(await screen.findByText('No tasks match the assignee filter.')).toBeInTheDocument();
      expect(screen.getByLabelText('Filter by assignee')).toBeInTheDocument();
    });

    it('carries both q and assignee when both are typed within the debounce window', async () => {
      vi.useFakeTimers({ shouldAdvanceTime: true });
      try {
        fetchMock.mockImplementation(() => json([task()]));
        render(<App />);
        await screen.findByText('Write spec');
        await userEvent.type(screen.getByLabelText('Filter by assignee'), 'Ana');
        await userEvent.type(screen.getByLabelText('Search tasks'), 'rep');
        await act(() => vi.advanceTimersByTimeAsync(300));
        await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=rep&assignee=Ana'));
      } finally {
        vi.useRealTimers();
      }
    });

    it('refetches with the assignee filter after create', async () => {
      fetchMock
        .mockReturnValueOnce(json([task()]))
        .mockReturnValueOnce(json([task({ assignee: 'Ana' })]))
        .mockReturnValueOnce(json(task({ id: ID_9, title: 'New' }), 201))
        .mockReturnValueOnce(json([task({ assignee: 'Ana' })]));
      render(<App />);
      await screen.findByText('Write spec');
      await userEvent.type(screen.getByLabelText('Filter by assignee'), 'Ana');
      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?assignee=Ana'));
      await userEvent.type(screen.getByLabelText('Title'), 'New');
      await userEvent.click(screen.getByRole('button', { name: 'Add task' }));
      await waitFor(() => expect(fetchMock).toHaveBeenCalledTimes(4));
      expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?assignee=Ana');
      expect(screen.queryByText('New')).not.toBeInTheDocument();
    });

    it('shows the error on 400 and keeps the old value', async () => {
      fetchMock
        .mockReturnValueOnce(json([task({ assignee: 'Ana' })]))
        .mockReturnValueOnce(json({ detail: 'Assignee is invalid' }, 400));
      render(<App />);
      const input = await screen.findByLabelText(/Assignee for/);
      await userEvent.clear(input);
      await userEvent.type(input, 'Bad');
      await userEvent.tab();
      expect(await screen.findByRole('alert')).toHaveTextContent('Assignee is invalid');
      expect(screen.getByText('Assigned to Ana')).toBeInTheDocument();
    });
  });

  describe('create failures keep the form', () => {
    const fillForm = async () => {
      await userEvent.type(screen.getByLabelText('Title'), 'Ship it');
      await userEvent.type(screen.getByLabelText('Description'), 'Details');
      await userEvent.type(screen.getByLabelText('Due date'), '2026-12-31');
      await userEvent.type(screen.getByLabelText('Assignee'), 'Ana');
      await userEvent.type(screen.getByRole('combobox', { name: 'Tags' }), 'api{Enter}');
    };
    const add = () => userEvent.click(screen.getByRole('button', { name: 'Add task' }));
    const expectFilled = () => {
      expect(screen.getByLabelText('Title')).toHaveValue('Ship it');
      expect(screen.getByLabelText('Description')).toHaveValue('Details');
      expect(screen.getByLabelText('Due date')).toHaveValue('2026-12-31');
      expect(screen.getByLabelText('Assignee')).toHaveValue('Ana');
      expect(screen.getByRole('button', { name: 'Remove api' })).toBeInTheDocument();
    };
    const expectEmpty = () => {
      expect(screen.getByLabelText('Title')).toHaveValue('');
      expect(screen.getByLabelText('Description')).toHaveValue('');
      expect(screen.getByLabelText('Due date')).toHaveValue('');
      expect(screen.getByLabelText('Assignee')).toHaveValue('');
      expect(screen.queryByRole('button', { name: 'Remove api' })).not.toBeInTheDocument();
    };
    const posts = () => fetchMock.mock.calls.filter(([, init]) => init?.method === 'POST');

    // Tag suggestions are fetched while typing in the tag box; answer them with an empty list.
    const route = (onPost: () => Promise<Response>, onList: () => Promise<Response> = () => json([])) =>
      fetchMock.mockImplementation((url: string, init?: RequestInit) => {
        if (init?.method === 'POST') return onPost();
        if (url.startsWith('/api/tags')) return json([]);
        return onList();
      });

    // Opens the app with an empty list, fills every field and presses Add task.
    const fillAndAdd = async () => {
      render(<App />);
      await screen.findByText(/no tasks yet/i);
      await fillForm();
      await add();
    };
    const tooManyRequests = () => json({ detail: 'Too many requests' }, 429);

    it.each([
      [
        'keepsAllFieldsWhenCreateIsRejectedWith400',
        () => json({ detail: 'Title is invalid' }, 400),
        'Title is invalid',
      ],
      ['keepsAllFieldsWhenCreateIsRateLimited', tooManyRequests, 'Too many requests'],
      [
        'keepsAllFieldsWhenCreateFailsWithNetworkError',
        () => Promise.reject(new TypeError('Failed to fetch')),
        'Failed to fetch',
      ],
    ])('%s', async (_name, onPost, message) => {
      route(onPost);
      await fillAndAdd();
      expect(await screen.findByText(message)).toBeInTheDocument();
      expectFilled();
    });

    it('addTaskIsEnabledAfterFailureAndResendsSameValues', async () => {
      route(tooManyRequests);
      await fillAndAdd();
      await screen.findByText('Too many requests');
      expect(screen.getByRole('button', { name: 'Add task' })).toBeEnabled();
      expect(screen.queryByRole('listitem')).not.toBeInTheDocument();

      await add();
      await waitFor(() => expect(posts()).toHaveLength(2));
      expect(posts()[1][1].body).toBe(posts()[0][1].body);
    });

    it('successAfterFailureClearsFormAndError', async () => {
      let attempt = 0;
      route(() => (++attempt === 1 ? tooManyRequests() : json(task({ id: ID_2, title: 'Ship it' }), 201)));
      await fillAndAdd();
      await screen.findByText('Too many requests');
      await add();
      expect(await screen.findByText('Ship it', { selector: 'li *' })).toBeInTheDocument();
      expect(screen.queryByText('Too many requests')).not.toBeInTheDocument();
      expectEmpty();
    });

    it('clearsFormWhenTaskIsCreatedButRefetchFails', async () => {
      let lists = 0;
      route(
        () => json(task({ id: ID_2, title: 'Ship it' }), 201),
        () => (++lists === 1 ? json([]) : Promise.reject(new TypeError('Failed to fetch'))),
      );
      render(<App />);
      await screen.findByText(/no tasks yet/i);
      await userEvent.selectOptions(screen.getByRole('combobox', { name: 'Sort by' }), 'DUE_DATE');
      await waitFor(() => expect(lists).toBe(2));
      await fillForm();
      await add();
      expect(
        await screen.findByText('Your task was created, but the list could not be refreshed. Reason: Failed to fetch'),
      ).toBeInTheDocument();
      expectEmpty();
      expect(posts()).toHaveLength(1);
    });

    it('clearsFormAfterSuccessfulCreate', async () => {
      route(() => json(task({ id: ID_2, title: 'Ship it' }), 201));
      await fillAndAdd();
      expect(await screen.findByText('Ship it', { selector: 'li *' })).toBeInTheDocument();
      expectEmpty();
      expect(screen.queryByRole('alert')).not.toBeInTheDocument();
    });

    it('failedCreateLeavesListUnchangedAndMakesNoListRequest', async () => {
      route(tooManyRequests, () => json([task()]));
      render(<App />);
      await screen.findByText('Write spec');
      await userEvent.type(screen.getByLabelText('Search tasks'), 'spec');
      await waitFor(() => expect(fetchMock).toHaveBeenLastCalledWith('/api/tasks?q=spec'));
      await userEvent.type(screen.getByLabelText('Title'), 'Ship it');
      const before = fetchMock.mock.calls.length;
      await add();
      await screen.findByText('Too many requests');

      expect(fetchMock.mock.calls.length).toBe(before + 1);
      expect(screen.getByText('Write spec')).toBeInTheDocument();
      expect(screen.getByLabelText('Search tasks')).toHaveValue('spec');
    });
  });
});
