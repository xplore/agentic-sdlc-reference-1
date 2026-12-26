import { render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import App from './App';
import { ID_1, json, task } from './test-helpers';

describe('App delete', () => {
  const fetchMock = vi.fn();
  let deleteAnswer: () => Promise<Response>;
  let listAnswer: () => Promise<Response>;

  beforeEach(() => {
    vi.stubGlobal('fetch', fetchMock);
    deleteAnswer = () => Promise.resolve(new Response(null, { status: 204 }));
    listAnswer = () => json([task()]);
    fetchMock.mockImplementation((_url: string, init?: RequestInit) =>
      init?.method === 'DELETE' ? deleteAnswer() : listAnswer(),
    );
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    fetchMock.mockReset();
  });

  const deleteCalls = () => fetchMock.mock.calls.filter(([, init]) => init?.method === 'DELETE');
  const open = async () => {
    render(<App />);
    await userEvent.click(await screen.findByRole('button', { name: 'Delete "Write spec"' }));
  };
  const confirm = () => userEvent.click(screen.getByRole('button', { name: 'Confirm delete' }));
  const errorText = 'Could not delete "Write spec". Reason: ';

  it('removes task after confirm and announces it', async () => {
    await open();
    expect(screen.getByRole('status')).toBeEmptyDOMElement();
    await confirm();
    await waitFor(() => expect(screen.queryByText('Write spec')).not.toBeInTheDocument());
    expect(deleteCalls()).toHaveLength(1);
    expect(deleteCalls()[0][0]).toBe(`/api/tasks/${ID_1}`);
    expect(screen.getByRole('status')).toHaveTextContent('Deleted "Write spec".');
    expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument();
    expect(screen.queryByRole('alert')).not.toBeInTheDocument();
  });

  it('status region exists with an empty list', async () => {
    listAnswer = () => json([]);
    render(<App />);
    await screen.findByText('No tasks yet. Add one above.');
    expect(screen.getByRole('status')).toBeInTheDocument();
  });

  it('404 counts as deleted', async () => {
    deleteAnswer = () => json({ detail: 'gone' }, 404);
    await open();
    await confirm();
    await waitFor(() => expect(screen.queryByText('Write spec')).not.toBeInTheDocument());
    expect(screen.getByRole('status')).toHaveTextContent('Deleted "Write spec".');
    expect(screen.queryByRole('alert')).not.toBeInTheDocument();
  });

  it.each([
    ['500', () => json({ detail: 'Server broke' }, 500), 'Server broke'],
    ['network error', () => Promise.reject(new Error('offline')), 'offline'],
  ])('failed delete (%s) keeps task and panel; exact message', async (_name, answer, reason) => {
    deleteAnswer = answer;
    await open();
    await confirm();
    expect(await screen.findByRole('alert')).toHaveTextContent(`${errorText}${reason}`);
    expect(screen.getByText('Write spec')).toBeInTheDocument();
    expect(screen.getByRole('alertdialog')).toBeInTheDocument();
    const confirmButton = screen.getByRole('button', { name: 'Confirm delete' });
    expect(confirmButton).not.toHaveAttribute('aria-disabled');
    expect(confirmButton).toHaveFocus();
  });

  it('cancel after failure keeps the message; a successful retry clears it', async () => {
    deleteAnswer = () => Promise.reject(new Error('offline'));
    await open();
    await confirm();
    await screen.findByRole('alert');
    await userEvent.click(screen.getByRole('button', { name: 'Cancel delete' }));
    expect(screen.getByRole('alert')).toHaveTextContent(`${errorText}offline`);

    deleteAnswer = () => Promise.resolve(new Response(null, { status: 204 }));
    await userEvent.click(screen.getByRole('button', { name: 'Delete "Write spec"' }));
    await confirm();
    await waitFor(() => expect(screen.queryByRole('alert')).not.toBeInTheDocument());
    expect(screen.getByRole('status')).toHaveTextContent('Deleted "Write spec".');
  });

  it('clears the announcement when a new delete starts', async () => {
    listAnswer = () => json([task(), task({ id: '00000000-0000-4000-8000-000000000002', title: 'Second' })]);
    render(<App />);
    await userEvent.click(await screen.findByRole('button', { name: 'Delete "Write spec"' }));
    await confirm();
    await waitFor(() => expect(screen.getByRole('status')).toHaveTextContent('Deleted "Write spec".'));
    deleteAnswer = () => new Promise<Response>(() => {});
    await userEvent.click(screen.getByRole('button', { name: 'Delete "Second"' }));
    await confirm();
    expect(screen.getByRole('status')).toBeEmptyDOMElement();
  });

  it.each([
    ['success', () => Promise.resolve(new Response(null, { status: 204 })), 'status', 'Deleted "Write spec".'],
    ['failure', () => Promise.reject(new Error('offline')), 'alert', `${errorText}offline`],
  ])('reload without the task during delete: %s', async (_name, answer, role, text) => {
    let finish!: () => void;
    deleteAnswer = () => new Promise<Response>((resolve, reject) => (finish = () => answer().then(resolve, reject)));
    await open();
    await confirm();
    listAnswer = () => json([]);
    await userEvent.selectOptions(screen.getByRole('combobox', { name: 'Sort by' }), 'DUE_DATE');
    await screen.findByText('No tasks yet. Add one above.');
    expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument();
    finish();
    await waitFor(() => expect(screen.getByRole(role)).toHaveTextContent(text));
  });

  it.each([
    ['in the panel', 'Confirm delete', true],
    ['elsewhere', 'History for "Write spec"', false],
  ])('focus after delete %s', async (_name, focusName, moves) => {
    let finish!: () => void;
    deleteAnswer = () =>
      new Promise<Response>((resolve) => (finish = () => resolve(new Response(null, { status: 204 }))));
    await open();
    await confirm();
    screen.getByRole('button', { name: focusName }).focus();
    finish();
    await waitFor(() => expect(screen.getByRole('status')).toHaveTextContent('Deleted'));
    if (moves) expect(screen.getByRole('status')).toHaveFocus();
    else expect(document.body).toHaveFocus();
  });
});
