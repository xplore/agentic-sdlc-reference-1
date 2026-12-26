import { render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import App from './App';
import { ID_1, ID_2, json, task } from './test-helpers';

describe('App status filter', () => {
  const fetchMock = vi.fn();
  const select = () => screen.getByRole('combobox', { name: 'Status' }) as HTMLSelectElement;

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

  it('a task that stays in the list is replaced without an announcement', async () => {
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

  it('failure of a search request reverts the status to the remembered one', async () => {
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
