import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, describe, expect, it, vi, type Mock } from 'vitest';
import type { NewTask } from '../api/tasks';
import { tagsApi } from '../api/tags';
import { TaskForm } from './TaskForm';

afterEach(() => vi.restoreAllMocks());

const createMock = (result: boolean) => vi.fn<(task: NewTask) => Promise<boolean>>().mockResolvedValue(result);

async function fill(onCreate: Mock<(task: NewTask) => Promise<boolean>>, tags: string[]) {
  vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
  render(<TaskForm onCreate={onCreate} />);
  await userEvent.type(screen.getByLabelText('Title'), 'Do it');
  for (const t of tags) await userEvent.type(screen.getByRole('combobox'), `${t}{Enter}`);
  await userEvent.click(screen.getByRole('button', { name: 'Add task' }));
}

describe('TaskForm tags', () => {
  it('submitsChosenTags', async () => {
    const onCreate = createMock(true);
    await fill(onCreate, ['api', 'ui']);
    expect(onCreate).toHaveBeenCalledWith(expect.objectContaining({ title: 'Do it', tags: ['api', 'ui'] }));
  });

  it('omitsTagsWhenNone', async () => {
    const onCreate = createMock(true);
    await fill(onCreate, []);
    expect(onCreate.mock.calls[0][0].tags).toBeUndefined();
  });

  it('clearsTagsAfterCreate', async () => {
    const onCreate = createMock(true);
    await fill(onCreate, ['api']);
    expect(await screen.findByLabelText('Title')).toHaveValue('');
    expect(screen.queryByRole('button', { name: 'Remove api' })).not.toBeInTheDocument();
  });
});

describe('TaskForm assignee', () => {
  it('sends assignee on create, null when blank', async () => {
    const onCreate = createMock(true);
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

describe('TaskForm after a create attempt', () => {
  async function fillAll(onCreate: Mock<(task: NewTask) => Promise<boolean>>) {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
    render(<TaskForm onCreate={onCreate} />);
    await userEvent.type(screen.getByLabelText('Title'), 'Do it');
    await userEvent.type(screen.getByLabelText('Description'), 'Details');
    await userEvent.type(screen.getByLabelText('Due date'), '2026-12-31');
    await userEvent.type(screen.getByLabelText('Assignee'), 'Ana');
    await userEvent.type(screen.getByRole('combobox'), 'api{Enter}');
    await userEvent.click(screen.getByRole('button', { name: 'Add task' }));
  }

  it('keepsFieldsWhenOnCreateResolvesFalse', async () => {
    await fillAll(createMock(false));
    expect(screen.getByLabelText('Title')).toHaveValue('Do it');
    expect(screen.getByLabelText('Description')).toHaveValue('Details');
    expect(screen.getByLabelText('Due date')).toHaveValue('2026-12-31');
    expect(screen.getByLabelText('Assignee')).toHaveValue('Ana');
    expect(screen.getByRole('button', { name: 'Remove api' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Add task' })).toBeEnabled();
  });

  it('clearsFieldsWhenOnCreateResolvesTrue', async () => {
    await fillAll(createMock(true));
    expect(screen.getByLabelText('Title')).toHaveValue('');
    expect(screen.getByLabelText('Description')).toHaveValue('');
    expect(screen.getByLabelText('Due date')).toHaveValue('');
    expect(screen.getByLabelText('Assignee')).toHaveValue('');
    expect(screen.queryByRole('button', { name: 'Remove api' })).not.toBeInTheDocument();
  });

  it('editingOneFieldAfterFailureKeepsTheOthers', async () => {
    await fillAll(createMock(false));
    await userEvent.type(screen.getByLabelText('Title'), '!');
    expect(screen.getByLabelText('Title')).toHaveValue('Do it!');
    expect(screen.getByLabelText('Description')).toHaveValue('Details');
    expect(screen.getByLabelText('Due date')).toHaveValue('2026-12-31');
    expect(screen.getByLabelText('Assignee')).toHaveValue('Ana');
    expect(screen.getByRole('button', { name: 'Remove api' })).toBeInTheDocument();
  });
});
