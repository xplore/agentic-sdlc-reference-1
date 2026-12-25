import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, describe, expect, it, vi, type Mock } from 'vitest';
import type { NewTask } from '../api/tasks';
import { tagsApi } from '../api/tags';
import { TaskForm } from './TaskForm';

afterEach(() => vi.restoreAllMocks());

async function fill(onCreate: Mock<(task: NewTask) => Promise<void>>, tags: string[]) {
  vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
  render(<TaskForm onCreate={onCreate} />);
  await userEvent.type(screen.getByLabelText('Title'), 'Do it');
  for (const t of tags) await userEvent.type(screen.getByRole('combobox'), `${t}{Enter}`);
  await userEvent.click(screen.getByRole('button', { name: 'Add task' }));
}

describe('TaskForm tags', () => {
  it('submitsChosenTags', async () => {
    const onCreate = vi.fn<(task: NewTask) => Promise<void>>().mockResolvedValue(undefined);
    await fill(onCreate, ['api', 'ui']);
    expect(onCreate).toHaveBeenCalledWith(expect.objectContaining({ title: 'Do it', tags: ['api', 'ui'] }));
  });

  it('omitsTagsWhenNone', async () => {
    const onCreate = vi.fn<(task: NewTask) => Promise<void>>().mockResolvedValue(undefined);
    await fill(onCreate, []);
    expect(onCreate.mock.calls[0][0].tags).toBeUndefined();
  });

  it('clearsTagsAfterCreate', async () => {
    const onCreate = vi.fn<(task: NewTask) => Promise<void>>().mockResolvedValue(undefined);
    await fill(onCreate, ['api']);
    expect(await screen.findByLabelText('Title')).toHaveValue('');
    expect(screen.queryByRole('button', { name: 'Remove api' })).not.toBeInTheDocument();
  });
});

describe('TaskForm assignee', () => {
  it('sends assignee on create, null when blank', async () => {
    const onCreate = vi.fn<(task: NewTask) => Promise<void>>().mockResolvedValue(undefined);
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
    render(<TaskForm onCreate={onCreate} />);
    expect(screen.getByLabelText('Assignee')).toHaveAttribute('maxLength', '40');
    await userEvent.type(screen.getByLabelText('Title'), 'A');
    await userEvent.type(screen.getByLabelText('Assignee'), ' Ana ');
    await userEvent.click(screen.getByRole('button', { name: 'Add task' }));
    expect(onCreate.mock.calls[0][0].assignee).toBe('Ana');

    await userEvent.type(screen.getByLabelText('Title'), 'B');
    await userEvent.click(screen.getByRole('button', { name: 'Add task' }));
    expect(onCreate.mock.calls[1][0].assignee).toBeNull();
  });
});
