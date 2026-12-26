import { render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { tagsApi } from '../api/tags';
import { ID_1, ID_2, task } from '../test-helpers';
import { TaskList } from './TaskList';

const tagged = (id = ID_1, title = 'Write spec') =>
  task({
    id,
    title,
    tags: [
      { id: 1, name: 'a', color: 'blue' },
      { id: 2, name: 'b', color: 'red' },
    ],
  });

const noop = () => {};
const TITLE = 'Write spec';
const editTagsButton = (title = TITLE) => screen.getByRole('button', { name: `Edit tags of "${title}"` });
const typeTags = (text: string) => userEvent.type(screen.getByRole('combobox', { name: 'Tags' }), text);
const save = () => userEvent.click(screen.getByRole('button', { name: 'Save tags' }));

function setup(
  onEditTags: (id: string, tags: string[]) => Promise<void> = () => Promise.resolve(),
  tasks = [tagged()],
) {
  const view = render(
    <TaskList
      tasks={tasks}
      onStatusChange={noop}
      onDueDateChange={noop}
      onDelete={noop}
      onEdit={() => Promise.resolve()}
      onEditTags={onEditTags}
    />,
  );
  return { view, onEditTags };
}

beforeEach(() => {
  vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
});
afterEach(() => vi.restoreAllMocks());

describe('TaskList tags form', () => {
  it('editTagsShowsCurrentTagsInTagInput', async () => {
    setup();
    await userEvent.click(editTagsButton());
    const form = screen.getByRole('form', { name: `Edit tags of "${TITLE}"` });
    expect(form).toHaveTextContent('a ×');
    expect(form).toHaveTextContent('b ×');
    expect(screen.getByRole('combobox', { name: 'Tags' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Save tags' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Cancel tags' })).toBeInTheDocument();
  });

  it('cancelSendsNoRequestAndKeepsTags', async () => {
    const { onEditTags } = setup(vi.fn());
    await userEvent.click(editTagsButton());
    await userEvent.click(screen.getByRole('button', { name: 'Remove a' }));
    await userEvent.click(screen.getByRole('button', { name: 'Cancel tags' }));
    expect(onEditTags).not.toHaveBeenCalled();
    expect(screen.queryByRole('form', { name: /Edit tags/ })).not.toBeInTheDocument();
    expect(screen.getByRole('list', { name: 'Tags' })).toHaveTextContent('a');
  });

  it.each([
    ['same tags', false],
    ['same tags in other case and order', true],
  ])('unchangedTagsSendNoRequest (%s)', async (_name, retype) => {
    const { onEditTags } = setup(vi.fn());
    await userEvent.click(editTagsButton());
    if (retype) {
      await userEvent.click(screen.getByRole('button', { name: 'Remove a' }));
      await userEvent.click(screen.getByRole('button', { name: 'Remove b' }));
      await typeTags('B,A,');
    }
    await save();
    expect(onEditTags).not.toHaveBeenCalled();
    expect(screen.queryByRole('form', { name: /Edit tags/ })).not.toBeInTheDocument();
  });

  it('hidesOtherControlsAndDisablesOtherEditButtonsWhileOpen', async () => {
    setup(vi.fn(), [tagged(ID_1, 'One'), tagged(ID_2, 'Two')]);
    await userEvent.click(editTagsButton('One'));
    for (const name of ['Delete "One"', 'History for "One"', 'Edit "One"', 'Edit tags of "One"']) {
      expect(screen.queryByRole('button', { name })).not.toBeInTheDocument();
    }
    expect(screen.queryByLabelText('Assignee for "One"')).not.toBeInTheDocument();
    expect(screen.queryByLabelText('Due date for "One"')).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Edit "Two"' })).toBeDisabled();
    expect(editTagsButton('Two')).toBeDisabled();
  });

  it.each([['Cancel tags'], ['Save tags']])('reenablesButtonsAfterCancelAndSave (%s)', async (button) => {
    setup(vi.fn().mockResolvedValue(undefined), [tagged(ID_1, 'One'), tagged(ID_2, 'Two')]);
    await userEvent.click(editTagsButton('One'));
    if (button === 'Save tags') await userEvent.click(screen.getByRole('button', { name: 'Remove a' }));
    await userEvent.click(screen.getByRole('button', { name: button }));
    await waitFor(() => expect(screen.queryByRole('form', { name: /Edit tags/ })).not.toBeInTheDocument());
    expect(editTagsButton('Two')).toBeEnabled();
    expect(screen.getByRole('button', { name: 'Edit "Two"' })).toBeEnabled();
  });

  it.each([
    ['title form', async () => userEvent.click(screen.getByRole('button', { name: 'Edit "One"' }))],
    ['tags form', async () => userEvent.click(editTagsButton('One'))],
  ])('otherEditButtonsAreDisabled while the %s is open', async (_name, open) => {
    setup(vi.fn(), [tagged(ID_1, 'One'), tagged(ID_2, 'Two')]);
    await open();
    expect(screen.getByRole('button', { name: 'Edit "Two"' })).toBeDisabled();
    expect(editTagsButton('Two')).toBeDisabled();
  });

  it('pendingTextBlocksSaveAndShowsExactAlert', async () => {
    const { onEditTags } = setup(vi.fn());
    await userEvent.click(editTagsButton());
    await typeTags('new');
    await save();
    expect(onEditTags).not.toHaveBeenCalled();
    expect(screen.getByRole('alert')).toHaveTextContent('Press Enter to add "new", or clear it, before you save.');
    expect(screen.getByRole('form', { name: /Edit tags/ })).toBeInTheDocument();
  });

  it.each([
    ['added with Enter', '{Enter}'],
    ['cleared', '{Control>}a{/Control}{Backspace}'],
  ])('alertGoesAwayWhenTextIsAddedOrCleared (%s)', async (_name, keys) => {
    setup(vi.fn());
    await userEvent.click(editTagsButton());
    await typeTags('new');
    await save();
    expect(screen.getByRole('alert')).toBeInTheDocument();
    await userEvent.type(screen.getByRole('combobox', { name: 'Tags' }), keys);
    await waitFor(() => expect(screen.queryByRole('alert')).not.toBeInTheDocument());
  });

  it('spacesOnlyTextCountsAsEmpty', async () => {
    const { onEditTags } = setup(vi.fn());
    await userEvent.click(editTagsButton());
    await typeTags('   ');
    await save();
    expect(onEditTags).not.toHaveBeenCalled();
    expect(screen.queryByRole('alert')).not.toBeInTheDocument();
    expect(screen.queryByRole('form', { name: /Edit tags/ })).not.toBeInTheDocument();
  });

  it('blurClosesSuggestionsInEditTagsForm', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([{ id: 9, name: 'backend', taskCount: 1, color: 'blue' }]);
    setup();
    await userEvent.click(editTagsButton());
    await typeTags('ba');
    await screen.findByRole('option', { name: 'backend' });
    await userEvent.tab();
    expect(screen.queryByRole('option')).not.toBeInTheDocument();
    expect(screen.getByRole('combobox', { name: 'Tags' })).toHaveValue('ba');
  });

  it('focusGoesToTagInputWhenOpened', async () => {
    setup();
    await userEvent.click(editTagsButton());
    expect(screen.getByRole('combobox', { name: 'Tags' })).toHaveFocus();
  });

  it.each([
    ['save', async () => userEvent.click(screen.getByRole('button', { name: 'Remove a' })), 'Save tags'],
    ['save without changes', async () => {}, 'Save tags'],
    ['cancel', async () => {}, 'Cancel tags'],
  ])('focusReturnsToEditTagsButton after %s', async (_name, prepare, button) => {
    setup(vi.fn().mockResolvedValue(undefined));
    await userEvent.click(editTagsButton());
    await prepare();
    await userEvent.click(screen.getByRole('button', { name: button }));
    await waitFor(() => expect(editTagsButton()).toHaveFocus());
  });

  it('focusGoesBackToTagInputAfterFailedSave', async () => {
    setup(vi.fn().mockRejectedValue(new Error('boom')));
    await userEvent.click(editTagsButton());
    await userEvent.click(screen.getByRole('button', { name: 'Remove a' }));
    await save();
    expect(await screen.findByRole('alert')).toHaveTextContent('boom');
    await waitFor(() => expect(screen.getByRole('combobox', { name: 'Tags' })).toHaveFocus());
  });
});
