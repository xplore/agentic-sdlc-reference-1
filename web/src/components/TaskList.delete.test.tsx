import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';
import { TaskList } from './TaskList';
import { ID_1, ID_2, task } from '../test-helpers';

const a = task({ id: ID_1, title: 'Write spec' });
const b = task({ id: ID_2, title: 'Other task' });
const base = { onStatusChange: vi.fn(), onDueDateChange: vi.fn(), onEdit: vi.fn() };

const deleteButton = (title: string) => screen.getByRole('button', { name: `Delete "${title}"` });
const panel = (title: string) => screen.queryByRole('alertdialog', { name: `Confirm delete "${title}"` });

function pending() {
  let resolve!: (ok: boolean) => void;
  const onDelete = vi.fn(() => new Promise<boolean>((r) => (resolve = r)));
  return { onDelete, resolve: (ok: boolean) => resolve(ok) };
}

async function openAndConfirm(onDelete: () => unknown, tasks = [a, b]) {
  const view = render(<TaskList tasks={tasks} {...base} onDelete={onDelete as () => Promise<boolean>} />);
  await userEvent.click(deleteButton('Write spec'));
  await userEvent.click(screen.getByRole('button', { name: 'Confirm delete' }));
  return view;
}

describe('TaskList delete confirmation', () => {
  it('asks before deleting and sends nothing', async () => {
    const onDelete = vi.fn();
    render(<TaskList tasks={[a]} {...base} onDelete={onDelete} />);
    await userEvent.click(deleteButton('Write spec'));
    const dialog = panel('Write spec')!;
    expect(dialog).toHaveTextContent('Delete task "Write spec"? Its history is deleted too. This cannot be undone.');
    expect(onDelete).not.toHaveBeenCalled();
  });

  it('deletes once confirmed', async () => {
    const onDelete = vi.fn().mockResolvedValue(true);
    render(<TaskList tasks={[a]} {...base} onDelete={onDelete} />);
    await userEvent.click(deleteButton('Write spec'));
    await userEvent.click(screen.getByRole('button', { name: 'Confirm delete' }));
    expect(onDelete).toHaveBeenCalledExactlyOnceWith(ID_1);
    expect(panel('Write spec')).not.toBeInTheDocument();
  });

  it.each([
    ['cancel', async () => userEvent.click(screen.getByRole('button', { name: 'Cancel delete' }))],
    ['escape in the panel', async () => userEvent.keyboard('{Escape}')],
  ])('%s closes the panel and restores focus', async (_name, close) => {
    const onDelete = vi.fn();
    render(<TaskList tasks={[a]} {...base} onDelete={onDelete} />);
    await userEvent.click(deleteButton('Write spec'));
    await close();
    expect(panel('Write spec')).not.toBeInTheDocument();
    expect(onDelete).not.toHaveBeenCalled();
    expect(deleteButton('Write spec')).toHaveFocus();
  });

  it('escape outside the panel does nothing', async () => {
    render(<TaskList tasks={[a]} {...base} onDelete={vi.fn()} />);
    await userEvent.click(deleteButton('Write spec'));
    screen.getByRole('button', { name: 'History for "Write spec"' }).focus();
    await userEvent.keyboard('{Escape}');
    expect(panel('Write spec')).toBeInTheDocument();
  });

  it('focuses cancel; panel has name and description; keyboard confirms', async () => {
    const onDelete = vi.fn().mockResolvedValue(true);
    render(<TaskList tasks={[a]} {...base} onDelete={onDelete} />);
    await userEvent.click(deleteButton('Write spec'));
    expect(screen.getByRole('button', { name: 'Cancel delete' })).toHaveFocus();
    const dialog = panel('Write spec')!;
    expect(dialog).toHaveAccessibleDescription(/Delete task "Write spec"\?/);
    await userEvent.tab();
    expect(screen.getByRole('button', { name: 'Confirm delete' })).toHaveFocus();
    await userEvent.keyboard('{Enter}');
    expect(onDelete).toHaveBeenCalledTimes(1);
  });

  it('only one confirmation at a time', async () => {
    render(<TaskList tasks={[a, b]} {...base} onDelete={vi.fn()} />);
    await userEvent.click(deleteButton('Write spec'));
    await userEvent.click(deleteButton('Other task'));
    expect(panel('Write spec')).not.toBeInTheDocument();
    expect(panel('Other task')).toBeInTheDocument();
  });

  it('double click confirms once', async () => {
    const { onDelete } = pending();
    await openAndConfirm(onDelete);
    await userEvent.dblClick(screen.getByRole('button', { name: 'Confirm delete' }));
    expect(onDelete).toHaveBeenCalledTimes(1);
  });

  it.each([
    ['Confirm delete', () => screen.getByRole('button', { name: 'Confirm delete' })],
    ['Cancel delete', () => screen.getByRole('button', { name: 'Cancel delete' })],
    ['Edit on this task', () => screen.getByRole('button', { name: 'Edit "Write spec"' })],
    ['Delete on this task', () => deleteButton('Write spec')],
    ['Delete on another task', () => deleteButton('Other task')],
  ])('controls do nothing while deleting: %s', async (_name, control) => {
    const { onDelete } = pending();
    await openAndConfirm(onDelete);
    const el = control();
    el.focus();
    await userEvent.click(el);
    expect(el).toHaveFocus();
    expect(el).toHaveAttribute('aria-disabled', 'true');
    expect(onDelete).toHaveBeenCalledTimes(1);
    expect(panel('Write spec')).toBeInTheDocument();
    expect(panel('Other task')).not.toBeInTheDocument();
    expect(screen.queryByLabelText('Edit title')).not.toBeInTheDocument();
  });

  it('escape does nothing while deleting', async () => {
    const { onDelete } = pending();
    await openAndConfirm(onDelete);
    await userEvent.keyboard('{Escape}');
    expect(panel('Write spec')).toBeInTheDocument();
  });

  it('keeps the panel open and usable when the delete fails', async () => {
    const onDelete = vi.fn().mockResolvedValue(false);
    await openAndConfirm(onDelete);
    expect(panel('Write spec')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Confirm delete' })).not.toHaveAttribute('aria-disabled');
  });

  it('panel survives reload; closes if task gone without a request', async () => {
    const onDelete = vi.fn();
    const { rerender } = render(<TaskList tasks={[a]} {...base} onDelete={onDelete} />);
    await userEvent.click(deleteButton('Write spec'));
    rerender(<TaskList tasks={[{ ...a, title: 'Renamed' }]} {...base} onDelete={onDelete} />);
    expect(within(panel('Renamed')!).getByText(/Delete task "Renamed"\?/)).toBeInTheDocument();
    rerender(<TaskList tasks={[b]} {...base} onDelete={onDelete} />);
    expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument();
    expect(onDelete).not.toHaveBeenCalled();
  });

  it('edit closes the panel of the same task', async () => {
    render(<TaskList tasks={[a]} {...base} onDelete={vi.fn()} />);
    await userEvent.click(deleteButton('Write spec'));
    await userEvent.click(screen.getByRole('button', { name: 'Edit "Write spec"' }));
    expect(panel('Write spec')).not.toBeInTheDocument();
    expect(screen.getByLabelText('Edit title')).toBeInTheDocument();
  });

  it('edit on another task leaves the panel open', async () => {
    render(<TaskList tasks={[a, b]} {...base} onDelete={vi.fn()} />);
    await userEvent.click(deleteButton('Write spec'));
    await userEvent.click(screen.getByRole('button', { name: 'Edit "Other task"' }));
    expect(panel('Write spec')).toBeInTheDocument();
  });

  it('aria-expanded follows panel', async () => {
    render(<TaskList tasks={[a]} {...base} onDelete={vi.fn()} />);
    expect(deleteButton('Write spec')).toHaveAttribute('aria-expanded', 'false');
    await userEvent.click(deleteButton('Write spec'));
    expect(deleteButton('Write spec')).toHaveAttribute('aria-expanded', 'true');
  });
});
