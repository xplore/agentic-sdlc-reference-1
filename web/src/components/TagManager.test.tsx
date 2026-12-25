import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { TagManager } from './TagManager';

const json = (body: unknown, status = 200, type = 'application/json') =>
  Promise.resolve(new Response(JSON.stringify(body), { status, headers: { 'Content-Type': type } }));

const TAGS = [
  { id: 1, name: 'api', taskCount: 1, color: 'blue' },
  { id: 2, name: 'Backend', taskCount: 2, color: 'orange' },
];

describe('TagManager', () => {
  const fetchMock = vi.fn();
  const onRenamed = vi.fn();
  const onDeleted = vi.fn();
  const onBack = vi.fn();
  const onColorChanged = vi.fn();

  const renderIt = () =>
    render(<TagManager onRenamed={onRenamed} onDeleted={onDeleted} onColorChanged={onColorChanged} onBack={onBack} />);

  beforeEach(() => vi.stubGlobal('fetch', fetchMock));
  afterEach(() => {
    vi.unstubAllGlobals();
    fetchMock.mockReset();
    onRenamed.mockReset();
    onDeleted.mockReset();
    onBack.mockReset();
  });

  it('listsTagsWithCounts', async () => {
    fetchMock.mockReturnValueOnce(json(TAGS));
    renderIt();
    expect(await screen.findByText('Backend')).toBeInTheDocument();
    expect(screen.getByText('(1 task)')).toBeInTheDocument();
    expect(screen.getByText('(2 tasks)')).toBeInTheDocument();
  });

  it('showsColourPicker', async () => {
    fetchMock.mockReturnValueOnce(json(TAGS));
    renderIt();
    const group = await screen.findByRole('group', { name: 'Colour for api' });
    expect(within(group).getAllByRole('button')).toHaveLength(8);
    expect(within(group).getByRole('button', { name: 'Blue' })).toHaveAttribute('aria-pressed', 'true');
    expect(within(group).getByRole('button', { name: 'Teal' })).toHaveAttribute('aria-pressed', 'false');
    expect(screen.getByTestId('chip-1')).toHaveStyle({ backgroundColor: '#1D4ED8' });
  });

  it('changesColour', async () => {
    fetchMock
      .mockReturnValueOnce(json(TAGS))
      .mockReturnValueOnce(json({ id: 1, name: 'api', taskCount: 1, color: 'teal' }));
    renderIt();
    const group = await screen.findByRole('group', { name: 'Colour for api' });
    await userEvent.click(within(group).getByRole('button', { name: 'Teal' }));
    expect(fetchMock).toHaveBeenLastCalledWith('/api/tags/1/color', {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: '{"color":"teal"}',
    });
    expect(await screen.findByTestId('chip-1')).toHaveStyle({ backgroundColor: '#0F766E' });
    expect(within(group).getByRole('button', { name: 'Teal' })).toHaveAttribute('aria-pressed', 'true');
    expect(onColorChanged).toHaveBeenCalled();
  });

  it('showsProblemDetailOnColourFailure', async () => {
    fetchMock
      .mockReturnValueOnce(json(TAGS))
      .mockReturnValueOnce(json({ detail: 'Unknown tag colour' }, 400, 'application/problem+json'));
    renderIt();
    const group = await screen.findByRole('group', { name: 'Colour for api' });
    await userEvent.click(within(group).getByRole('button', { name: 'Teal' }));
    expect(await screen.findByText('Unknown tag colour')).toBeInTheDocument();
    expect(within(group).getByRole('button', { name: 'Blue' })).toHaveAttribute('aria-pressed', 'true');
    expect(onColorChanged).not.toHaveBeenCalled();
  });

  it('showsGenericErrorOnColourFailure', async () => {
    fetchMock
      .mockReturnValueOnce(json(TAGS))
      .mockReturnValueOnce(Promise.resolve(new Response('<html>', { status: 502 })));
    renderIt();
    const group = await screen.findByRole('group', { name: 'Colour for api' });
    await userEvent.click(within(group).getByRole('button', { name: 'Teal' }));
    expect(await screen.findByText('Something went wrong. Please try again.')).toBeInTheDocument();
  });

  it('showsEmptyState', async () => {
    fetchMock.mockReturnValueOnce(json([]));
    renderIt();
    expect(await screen.findByText('No tags yet.')).toBeInTheDocument();
  });

  it('goes back', async () => {
    fetchMock.mockReturnValueOnce(json([]));
    renderIt();
    await userEvent.click(await screen.findByRole('button', { name: 'Back to tasks' }));
    expect(onBack).toHaveBeenCalled();
  });

  it('renamesTag', async () => {
    fetchMock.mockReturnValueOnce(json(TAGS)).mockReturnValueOnce(json({ id: 1, name: 'Server', taskCount: 1 }));
    renderIt();
    await userEvent.click(await screen.findByRole('button', { name: 'Rename api' }));
    const input = screen.getByLabelText('New name for api');
    await userEvent.clear(input);
    await userEvent.type(input, 'Server');
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));

    expect(await screen.findByText('Server')).toBeInTheDocument();
    expect(fetchMock).toHaveBeenLastCalledWith(
      '/api/tags/1',
      expect.objectContaining({ method: 'PUT', body: '{"name":"Server"}' }),
    );
    expect(onRenamed).toHaveBeenCalledWith('api', 'Server');
  });

  it('showsProblemDetailOnConflict', async () => {
    fetchMock
      .mockReturnValueOnce(json(TAGS))
      .mockReturnValueOnce(json({ detail: "A tag named 'Backend' already exists." }, 409, 'application/problem+json'));
    renderIt();
    await userEvent.click(await screen.findByRole('button', { name: 'Rename api' }));
    const input = screen.getByLabelText('New name for api');
    await userEvent.clear(input);
    await userEvent.type(input, 'Backend');
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));

    expect(await screen.findByRole('alert')).toHaveTextContent("A tag named 'Backend' already exists.");
    expect(onRenamed).not.toHaveBeenCalled();
    await userEvent.click(screen.getByRole('button', { name: 'Cancel' }));
    expect(screen.getByText('api')).toBeInTheDocument();
  });

  it('deleteNeedsConfirmation', async () => {
    fetchMock.mockReturnValueOnce(json(TAGS)).mockReturnValueOnce(Promise.resolve(new Response(null, { status: 204 })));
    renderIt();
    await userEvent.click(await screen.findByRole('button', { name: 'Delete Backend' }));
    const dialog = screen.getByRole('alertdialog');
    expect(within(dialog).getByText(/Delete tag "Backend"\? It is used by 2 tasks\./)).toBeInTheDocument();
    expect(fetchMock).toHaveBeenCalledTimes(1);

    await userEvent.click(within(dialog).getByRole('button', { name: 'Confirm delete' }));

    expect(fetchMock).toHaveBeenLastCalledWith('/api/tags/2', { method: 'DELETE' });
    expect(await screen.findByText('api')).toBeInTheDocument();
    expect(screen.queryByText('Backend')).not.toBeInTheDocument();
    expect(onDeleted).toHaveBeenCalledWith('Backend');
  });

  it('cancelDeleteCallsNothing', async () => {
    fetchMock.mockReturnValueOnce(json(TAGS));
    renderIt();
    await userEvent.click(await screen.findByRole('button', { name: 'Delete Backend' }));
    await userEvent.click(screen.getByRole('button', { name: 'Cancel delete' }));
    expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument();
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(onDeleted).not.toHaveBeenCalled();
  });

  it('showsGenericErrorOnFailure', async () => {
    fetchMock
      .mockReturnValueOnce(json(TAGS))
      .mockReturnValueOnce(Promise.resolve(new Response('oops', { status: 500 })));
    renderIt();
    await userEvent.click(await screen.findByRole('button', { name: 'Delete api' }));
    await userEvent.click(screen.getByRole('button', { name: 'Confirm delete' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('Something went wrong');
    expect(screen.getByRole('button', { name: 'Rename Backend' })).toBeEnabled();
  });

  const deferred = () => {
    let resolve!: (r: Response) => void;
    const promise = new Promise<Response>((r) => (resolve = r));
    return { promise, resolve };
  };

  const startRename = async () => {
    await userEvent.click(await screen.findByRole('button', { name: 'Rename api' }));
    const input = screen.getByLabelText('New name for api');
    await userEvent.clear(input);
    await userEvent.type(input, 'Server');
  };

  it('saveIsDisabledWhileRenameInFlight', async () => {
    const d = deferred();
    fetchMock.mockReturnValueOnce(json(TAGS)).mockReturnValueOnce(d.promise);
    renderIt();
    await startRename();
    const save = screen.getByRole('button', { name: 'Save' });
    await userEvent.click(save);
    expect(save).toBeDisabled();
    await userEvent.click(save);
    expect(fetchMock).toHaveBeenCalledTimes(2);
    d.resolve(
      new Response(JSON.stringify({ id: 1, name: 'Server', taskCount: 1 }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' },
      }),
    );
    expect(await screen.findByText('Server')).toBeInTheDocument();
  });

  it('confirmDeleteIsDisabledWhileDeleteInFlight', async () => {
    const d = deferred();
    fetchMock.mockReturnValueOnce(json(TAGS)).mockReturnValueOnce(d.promise);
    renderIt();
    await userEvent.click(await screen.findByRole('button', { name: 'Delete Backend' }));
    const confirm = screen.getByRole('button', { name: 'Confirm delete' });
    await userEvent.click(confirm);
    expect(confirm).toBeDisabled();
    await userEvent.click(confirm);
    expect(fetchMock).toHaveBeenCalledTimes(2);
    d.resolve(new Response(null, { status: 204 }));
    await waitFor(() => expect(onDeleted).toHaveBeenCalledTimes(1));
  });

  it('saveIgnoresSecondClickInSameTick', async () => {
    const d = deferred();
    fetchMock.mockReturnValueOnce(json(TAGS)).mockReturnValueOnce(d.promise);
    renderIt();
    await startRename();
    const save = screen.getByRole('button', { name: 'Save' });
    act(() => {
      fireEvent.click(save);
      fireEvent.click(save);
    });
    expect(fetchMock).toHaveBeenCalledTimes(2);
    d.resolve(
      new Response(JSON.stringify({ id: 1, name: 'Server', taskCount: 1 }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' },
      }),
    );
    expect(await screen.findByText('Server')).toBeInTheDocument();
  });

  it('confirmDeleteIgnoresSecondClickInSameTick', async () => {
    const d = deferred();
    fetchMock.mockReturnValueOnce(json(TAGS)).mockReturnValueOnce(d.promise);
    renderIt();
    await userEvent.click(await screen.findByRole('button', { name: 'Delete Backend' }));
    const confirm = screen.getByRole('button', { name: 'Confirm delete' });
    act(() => {
      fireEvent.click(confirm);
      fireEvent.click(confirm);
    });
    expect(fetchMock).toHaveBeenCalledTimes(2);
    d.resolve(new Response(null, { status: 204 }));
    await waitFor(() => expect(onDeleted).toHaveBeenCalledTimes(1));
  });

  it('saveReenabledAfterFailure', async () => {
    fetchMock
      .mockReturnValueOnce(json(TAGS))
      .mockReturnValueOnce(Promise.resolve(new Response('oops', { status: 500 })));
    renderIt();
    await startRename();
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    expect(await screen.findByRole('alert')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Save' })).toBeEnabled();
  });

  it('confirmDeleteReenabledAfterFailure', async () => {
    fetchMock
      .mockReturnValueOnce(json(TAGS))
      .mockReturnValueOnce(Promise.resolve(new Response('oops', { status: 500 })));
    renderIt();
    await userEvent.click(await screen.findByRole('button', { name: 'Delete api' }));
    await userEvent.click(screen.getByRole('button', { name: 'Confirm delete' }));
    expect(await screen.findByRole('alert')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Confirm delete' })).toBeEnabled();
  });

  it('shows a generic error when the list cannot be loaded', async () => {
    fetchMock.mockReturnValueOnce(Promise.resolve(new Response('oops', { status: 500 })));
    renderIt();
    expect(await screen.findByRole('alert')).toHaveTextContent('Something went wrong');
  });
});
