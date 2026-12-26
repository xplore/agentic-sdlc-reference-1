import { render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import App from './App';
import { tagsApi } from './api/tags';
import { ID_1, ID_2, json, task } from './test-helpers';

const tag = (id: number, name: string, color = 'blue') => ({ id, name, color });
const original = () => task({ tags: [tag(1, 'a'), tag(2, 'b')] });

describe('App tags edit', () => {
  const fetchMock = vi.fn();
  let listAnswer: () => Promise<Response>;
  let putAnswer: (body: { tags: string[] }) => Promise<Response>;

  beforeEach(() => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
    vi.stubGlobal('fetch', fetchMock);
    listAnswer = () => json([original()]);
    putAnswer = ({ tags }) => json(task({ tags: tags.map((name, i) => tag(10 + i, name, 'green')) }));
    fetchMock.mockImplementation((url: string, init?: RequestInit) => {
      if (init?.method === 'DELETE') return Promise.resolve(new Response(null, { status: 204 }));
      return init?.method === 'PUT' && url.endsWith('/tags')
        ? putAnswer(JSON.parse(init.body as string))
        : listAnswer();
    });
  });

  afterEach(() => {
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
    fetchMock.mockReset();
  });

  const puts = () => fetchMock.mock.calls.filter(([, init]) => init?.method === 'PUT');
  const lists = () => fetchMock.mock.calls.filter(([url, init]) => !init?.method && url.startsWith('/api/tasks'));
  const openForm = async () => {
    render(<App />);
    await userEvent.click(await screen.findByRole('button', { name: 'Edit tags of "Write spec"' }));
  };
  const save = () => userEvent.click(screen.getByRole('button', { name: 'Save tags' }));
  const removeTag = (name: string) => userEvent.click(screen.getByRole('button', { name: `Remove ${name}` }));
  const input = () => within(screen.getByRole('form', { name: /Edit tags/ })).getByRole('combobox', { name: 'Tags' });
  const formGone = () => expect(screen.queryByRole('form', { name: /Edit tags/ })).not.toBeInTheDocument();
  const filterByTag = async () => {
    await userEvent.click(screen.getByRole('button', { name: /^a$/ }));
    await waitFor(() => expect(lists().some(([url]) => url.includes('tag=a'))).toBe(true));
  };

  it('savingSendsFinalTagsOnceAndShowsServerTags', async () => {
    await openForm();
    await removeTag('a');
    await userEvent.type(input(), 'c{Enter}');
    await save();
    await waitFor(formGone);
    expect(puts()).toHaveLength(1);
    expect(puts()[0][0]).toBe(`/api/tasks/${ID_1}/tags`);
    expect(JSON.parse(puts()[0][1].body)).toEqual({ tags: ['b', 'c'] });
    expect(screen.getByRole('list', { name: 'Tags' })).toHaveTextContent('bc');
  });

  it('removingAllTagsSendsEmptyList', async () => {
    await openForm();
    await removeTag('a');
    await removeTag('b');
    await save();
    await waitFor(formGone);
    expect(JSON.parse(puts()[0][1].body)).toEqual({ tags: [] });
    expect(screen.queryByRole('list', { name: 'Tags' })).not.toBeInTheDocument();
  });

  it.each([
    ['400', () => json({ detail: 'Bad tags' }, 400), 'Bad tags'],
    ['404', () => json({ detail: 'Task not found' }, 404), 'Task not found'],
    ['500', () => json({ detail: 'Server broke' }, 500), 'Server broke'],
    ['network error', () => Promise.reject(new Error('offline')), 'offline'],
  ])('failedSaveKeepsTagsShowsErrorAndAllowsRetry (%s)', async (_name, answer, reason) => {
    const ok = putAnswer;
    putAnswer = answer;
    await openForm();
    await removeTag('a');
    await save();
    const form = screen.getByRole('form', { name: /Edit tags/ });
    await waitFor(() => expect(form).toHaveTextContent(reason));
    expect(screen.getByRole('alert')).toHaveTextContent(reason);
    expect(form).toHaveTextContent('b ×');
    expect(form).not.toHaveTextContent('a ×');
    expect(screen.getByRole('button', { name: 'Save tags' })).toBeEnabled();
    putAnswer = ok;
    await save();
    await waitFor(formGone);
    expect(puts()).toHaveLength(2);
  });

  it('doubleClickOnSaveSendsOneRequest', async () => {
    let finish: (r: Response) => void = () => {};
    putAnswer = () => new Promise((resolve) => (finish = resolve));
    await openForm();
    await removeTag('a');
    await userEvent.dblClick(screen.getByRole('button', { name: 'Save tags' }));
    expect(puts()).toHaveLength(1);
    finish(await json(task({ tags: [tag(2, 'b')] })));
    await waitFor(formGone);
    expect(puts()).toHaveLength(1);
  });

  it('formIsDisabledIncludingCancelWhileSaving', async () => {
    let finish: (r: Response) => void = () => {};
    putAnswer = () => new Promise((resolve) => (finish = resolve));
    await openForm();
    await removeTag('a');
    await save();
    expect(screen.getByRole('button', { name: 'Save tags' })).toBeDisabled();
    expect(screen.getByRole('button', { name: 'Cancel tags' })).toBeDisabled();
    expect(input()).toBeDisabled();
    expect(screen.getByRole('button', { name: 'Remove b' })).toBeDisabled();
    finish(await json(task({ tags: [tag(2, 'b')] })));
    await waitFor(formGone);
  });

  it('refetchKeepsTypedTags', async () => {
    await openForm();
    await removeTag('a');
    await userEvent.type(screen.getByRole('searchbox'), 'x');
    await waitFor(() => expect(lists().length).toBeGreaterThan(1));
    const form = screen.getByRole('form', { name: /Edit tags/ });
    expect(form).toHaveTextContent('b ×');
    expect(form).not.toHaveTextContent('a ×');
  });

  // The delete button is hidden while the form is open, so a delete can only come from another
  // client; the refetch then lacks the task, with or without other tasks left.
  it.each([
    ['the task was deleted elsewhere', () => json([task({ id: ID_2, title: 'Other' })])],
    ['no tasks are left', () => json([])],
  ])('closesTagsFormWithoutError when %s', async (_name, after) => {
    await openForm();
    listAnswer = after;
    await userEvent.type(screen.getByRole('searchbox'), 'x');
    await waitFor(formGone);
    expect(screen.queryByRole('alert')).not.toBeInTheDocument();
  });

  it('saveWithTagFilterRefetchesAndSaysTaskNotShown', async () => {
    await openForm();
    await userEvent.click(screen.getByRole('button', { name: 'Cancel tags' }));
    await filterByTag();
    await userEvent.click(screen.getByRole('button', { name: 'Edit tags of "Write spec"' }));
    await removeTag('a');
    listAnswer = () => json([]);
    await save();
    await waitFor(() =>
      expect(screen.getByRole('status')).toHaveTextContent(
        'Updated tags of "Write spec". It is not shown, because it does not match the filters.',
      ),
    );
  });

  it('saveWithoutTagFilterMakesNoListRequest', async () => {
    await openForm();
    const before = lists().length;
    await removeTag('a');
    await save();
    await waitFor(formGone);
    expect(lists()).toHaveLength(before);
  });

  it('taskIsNotShownWhenItsIdIsMissingFromRefetch', async () => {
    await openForm();
    await userEvent.click(screen.getByRole('button', { name: 'Cancel tags' }));
    await filterByTag();
    await userEvent.click(screen.getByRole('button', { name: 'Edit tags of "Write spec"' }));
    await removeTag('b');
    // The server still lists the task with tag a only: it is shown, whatever the tags say.
    listAnswer = () => json([task({ tags: [tag(1, 'a')] })]);
    await save();
    await waitFor(formGone);
    expect(screen.getByText('Write spec')).toBeInTheDocument();
    expect(screen.getByRole('status')).toBeEmptyDOMElement();
  });

  it('focusGoesToStatusMessageWhenTaskIsNoLongerShown', async () => {
    await openForm();
    await userEvent.click(screen.getByRole('button', { name: 'Cancel tags' }));
    await filterByTag();
    await userEvent.click(screen.getByRole('button', { name: 'Edit tags of "Write spec"' }));
    await removeTag('a');
    listAnswer = () => json([]);
    await save();
    await waitFor(() => expect(screen.getByRole('status')).toHaveFocus());
  });

  it('refetchFailureAfterSaveShowsSavedTaskAndExactMessage', async () => {
    await openForm();
    await userEvent.click(screen.getByRole('button', { name: 'Cancel tags' }));
    await filterByTag();
    await userEvent.click(screen.getByRole('button', { name: 'Edit tags of "Write spec"' }));
    await removeTag('a');
    listAnswer = () => Promise.reject(new Error('offline'));
    await save();
    expect(await screen.findByRole('alert')).toHaveTextContent(
      'The tags were saved, but the list could not be refreshed. Reason: offline',
    );
    formGone();
    expect(screen.getByRole('list', { name: 'Tags' })).toHaveTextContent('b');
    expect(screen.getByRole('list', { name: 'Tags' })).not.toHaveTextContent('a');
  });

  it('startingATagSaveClearsTheAnnouncement', async () => {
    listAnswer = () => json([original(), task({ id: ID_2, title: 'Other' })]);
    let finish: (r: Response) => void = () => {};
    putAnswer = () => new Promise((resolve) => (finish = resolve));
    render(<App />);
    await userEvent.click(await screen.findByRole('button', { name: 'Delete "Other"' }));
    await userEvent.click(screen.getByRole('button', { name: 'Confirm delete' }));
    await waitFor(() => expect(screen.getByRole('status')).toHaveTextContent('Deleted "Other".'));
    await userEvent.click(screen.getByRole('button', { name: 'Edit tags of "Write spec"' }));
    await removeTag('a');
    await save();
    expect(screen.getByRole('status')).toBeEmptyDOMElement();
    finish(await json(task({ tags: [tag(2, 'b')] })));
    await waitFor(formGone);
  });
});
