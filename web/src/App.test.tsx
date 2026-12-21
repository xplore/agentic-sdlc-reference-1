import { render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import App from './App';
import type { Task } from './api/tasks';

const task = (overrides: Partial<Task> = {}): Task => ({
  id: '1',
  title: 'Write spec',
  description: null,
  status: 'TODO',
  createdAt: '2026-01-01T00:00:00Z',
  updatedAt: '2026-01-01T00:00:00Z',
  ...overrides,
});

const json = (body: unknown, status = 200) =>
  Promise.resolve(new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } }));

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

  it('shows an empty state', async () => {
    fetchMock.mockReturnValueOnce(json([]));
    render(<App />);
    expect(await screen.findByText(/no tasks yet/i)).toBeInTheDocument();
  });

  it('creates a task', async () => {
    fetchMock.mockReturnValueOnce(json([])).mockReturnValueOnce(json(task({ id: '2', title: 'Ship it' }), 201));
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
    await waitFor(() => expect(screen.queryByText('Write spec')).not.toBeInTheDocument());
  });

  it('shows API errors', async () => {
    fetchMock.mockReturnValueOnce(json({ detail: 'Database unavailable' }, 503));
    render(<App />);
    expect(await screen.findByRole('alert')).toHaveTextContent('Database unavailable');
  });
});
