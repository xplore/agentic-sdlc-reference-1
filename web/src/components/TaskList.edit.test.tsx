import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';
import { ApiError } from '../api/tasks';
import { TaskList } from './TaskList';
import type { Task } from '../api/tasks';

const task: Task = {
  id: '3f2b8c1e-9a4d-4e6f-8b2a-1c3d5e7f9a0b',
  title: 'Write spec',
  description: 'Some details',
  status: 'TODO',
  dueDate: null,
  overdue: false,
  createdAt: '2026-01-01T10:00:00Z',
  updatedAt: '2026-01-01T10:00:00Z',
  tags: [],
  assignee: null,
  version: 3,
};
const other: Task = { ...task, id: '3f2b8c1e-9a4d-4e6f-8b2a-1c3d5e7f9a0c', title: 'Other task' };

const base = { onStatusChange: vi.fn(), onDueDateChange: vi.fn(), onDelete: vi.fn() };

describe('TaskList edit form', () => {
  it('editFormShowsCurrentValues', async () => {
    render(<TaskList tasks={[task]} {...base} onEdit={vi.fn()} />);
    await userEvent.click(screen.getByRole('button', { name: 'Edit "Write spec"' }));
    expect(screen.getByLabelText('Edit title')).toHaveValue('Write spec');
    expect(screen.getByLabelText('Edit description')).toHaveValue('Some details');
  });

  it('saves with the version the task had when the form was opened', async () => {
    const onEdit = vi.fn().mockResolvedValue(undefined);
    const { rerender } = render(<TaskList tasks={[task]} {...base} onEdit={onEdit} />);
    await userEvent.click(screen.getByRole('button', { name: 'Edit "Write spec"' }));
    rerender(<TaskList tasks={[{ ...task, version: 9 }]} {...base} onEdit={onEdit} />);
    await userEvent.clear(screen.getByLabelText('Edit description'));
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    expect(onEdit).toHaveBeenCalledWith(task.id, { title: 'Write spec', description: '', version: 3 });
  });

  it('cancelSendsNoRequest', async () => {
    const onEdit = vi.fn();
    render(<TaskList tasks={[task]} {...base} onEdit={onEdit} />);
    await userEvent.click(screen.getByRole('button', { name: 'Edit "Write spec"' }));
    await userEvent.click(screen.getByRole('button', { name: 'Cancel' }));
    expect(onEdit).not.toHaveBeenCalled();
    expect(screen.queryByLabelText('Edit title')).not.toBeInTheDocument();
    expect(screen.getByText('Write spec')).toBeInTheDocument();
  });

  it('blocks submit with a blank title', async () => {
    const onEdit = vi.fn();
    render(<TaskList tasks={[task]} {...base} onEdit={onEdit} />);
    await userEvent.click(screen.getByRole('button', { name: 'Edit "Write spec"' }));
    await userEvent.clear(screen.getByLabelText('Edit title'));
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    expect(onEdit).not.toHaveBeenCalled();
    expect(screen.getByRole('alert')).toHaveTextContent('Title must not be blank.');
  });

  it('showsServerErrorAndKeepsText', async () => {
    const onEdit = vi.fn().mockRejectedValue(new ApiError('title: size must be at most 200', 400));
    render(<TaskList tasks={[task]} {...base} onEdit={onEdit} />);
    await userEvent.click(screen.getByRole('button', { name: 'Edit "Write spec"' }));
    await userEvent.type(screen.getByLabelText('Edit title'), ' more');
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('size must be at most 200');
    expect(screen.getByLabelText('Edit title')).toHaveValue('Write spec more');
    expect(screen.queryByRole('button', { name: 'Reload' })).not.toBeInTheDocument();
  });

  it('shows Reload on a conflict and keeps the text', async () => {
    const onEdit = vi.fn().mockRejectedValue(new ApiError('The task was modified by someone else.', 409));
    const onReload = vi.fn();
    render(<TaskList tasks={[task]} {...base} onEdit={onEdit} onReload={onReload} />);
    await userEvent.click(screen.getByRole('button', { name: 'Edit "Write spec"' }));
    await userEvent.type(screen.getByLabelText('Edit title'), '!');
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('modified by someone else');
    expect(screen.getByLabelText('Edit title')).toHaveValue('Write spec!');
    expect(onReload).not.toHaveBeenCalled();

    await userEvent.click(screen.getByRole('button', { name: 'Reload' }));
    expect(onReload).toHaveBeenCalledTimes(1);
    expect(screen.queryByLabelText('Edit title')).not.toBeInTheDocument();
  });

  it('disablesEditOnOtherTasksWhileAFormIsOpen', async () => {
    render(<TaskList tasks={[task, other]} {...base} onEdit={vi.fn()} />);
    await userEvent.click(screen.getByRole('button', { name: 'Edit "Write spec"' }));
    await userEvent.type(screen.getByLabelText('Edit title'), '!');

    expect(screen.getByRole('button', { name: 'Edit "Other task"' })).toBeDisabled();
    expect(screen.getByLabelText('Edit title')).toHaveValue('Write spec!');
  });

  it('reenablesEditAfterCancel', async () => {
    render(<TaskList tasks={[task, other]} {...base} onEdit={vi.fn()} />);
    await userEvent.click(screen.getByRole('button', { name: 'Edit "Write spec"' }));
    await userEvent.click(screen.getByRole('button', { name: 'Cancel' }));

    expect(screen.getByRole('button', { name: 'Edit "Other task"' })).toBeEnabled();
  });

  it('reenablesEditAfterSave', async () => {
    render(<TaskList tasks={[task, other]} {...base} onEdit={vi.fn().mockResolvedValue(undefined)} />);
    await userEvent.click(screen.getByRole('button', { name: 'Edit "Write spec"' }));
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));

    await vi.waitFor(() => expect(screen.getByRole('button', { name: 'Edit "Other task"' })).toBeEnabled());
  });

  it('hidesOtherControlsOfTheTaskBeingEdited', async () => {
    render(<TaskList tasks={[task, other]} {...base} onEdit={vi.fn()} />);
    await userEvent.click(screen.getByRole('button', { name: 'Edit "Write spec"' }));
    expect(screen.queryByLabelText('Assignee for "Write spec"')).not.toBeInTheDocument();
    expect(screen.queryByLabelText('Due date for "Write spec"')).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: /Move "Write spec"/ })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Delete "Write spec"' })).not.toBeInTheDocument();
    expect(screen.getByLabelText('Assignee for "Other task"')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: /Move "Other task"/ })).toBeInTheDocument();
  });
});
