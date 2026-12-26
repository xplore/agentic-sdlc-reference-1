import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { TaskList } from './TaskList';
import type { Task } from '../api/tasks';

const task: Task = {
  id: '3f2b8c1e-9a4d-4e6f-8b2a-1c3d5e7f9a0b',
  title: 'Write spec',
  description: null,
  status: 'IN_PROGRESS',
  dueDate: null,
  overdue: false,
  createdAt: '2026-01-01T10:00:00Z',
  updatedAt: '2026-01-01T10:00:00Z',
  tags: [],
  assignee: null,
  version: 0,
};

function renderList() {
  render(<TaskList tasks={[task]} onStatusChange={vi.fn()} onDueDateChange={vi.fn()} onDelete={vi.fn()} />);
}

describe('TaskList history', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('showsAndHidesHistory', async () => {
    const entries = [
      { fromStatus: null, toStatus: 'TODO', changedAt: '2026-01-01T10:00:00Z' },
      { fromStatus: 'TODO', toStatus: 'IN_PROGRESS', changedAt: '2026-01-02T10:00:00Z' },
    ];
    const fetchMock = vi.fn().mockResolvedValue(new Response(JSON.stringify(entries), { status: 200 }));
    vi.stubGlobal('fetch', fetchMock);
    renderList();

    await userEvent.click(screen.getByRole('button', { name: /History for/ }));

    expect(await screen.findByText(/Created as To do/)).toBeInTheDocument();
    expect(screen.getByText(/To do → In progress/)).toBeInTheDocument();
    expect(fetchMock).toHaveBeenCalledWith(`/api/tasks/${task.id}/history`);

    await userEvent.click(screen.getByRole('button', { name: /History for/ }));
    expect(screen.queryByText(/Created as To do/)).not.toBeInTheDocument();
  });

  it('showsMessageForEmptyHistory', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response('[]', { status: 200 })));
    renderList();

    await userEvent.click(screen.getByRole('button', { name: /History for/ }));

    expect(await screen.findByText('No history yet.')).toBeInTheDocument();
  });

  it('showsMessageWhenHistoryFails', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response('{}', { status: 500 })));
    renderList();

    await userEvent.click(screen.getByRole('button', { name: /History for/ }));

    expect(await screen.findByText('Could not load history.')).toBeInTheDocument();
  });
});

describe('TaskList tags', () => {
  it('showsTagsAsColouredChips', () => {
    const tagged = { ...task, tags: [{ id: 1, name: 'Backend', color: 'orange' }] };
    render(<TaskList tasks={[tagged]} onStatusChange={vi.fn()} onDueDateChange={vi.fn()} onDelete={vi.fn()} />);
    expect(screen.getByRole('button', { name: 'Backend' })).toHaveStyle({
      backgroundColor: '#C2410C',
      color: '#FFFFFF',
    });
  });

  it('shows tags as buttons', async () => {
    const onTagClick = vi.fn();
    const tagged = { ...task, tags: [{ id: 1, name: 'Backend', color: 'blue' }] };
    render(
      <TaskList
        tasks={[tagged, { ...task, id: 'x', title: 'Plain' }]}
        onTagClick={onTagClick}
        onStatusChange={vi.fn()}
        onDueDateChange={vi.fn()}
        onDelete={vi.fn()}
      />,
    );
    await userEvent.click(screen.getByRole('button', { name: 'Backend' }));
    expect(onTagClick).toHaveBeenCalledWith('Backend');
    expect(screen.getAllByRole('list', { name: 'Tags' })).toHaveLength(1);
  });
});

describe('TaskList assignee', () => {
  const props = { onStatusChange: vi.fn(), onDueDateChange: vi.fn(), onDelete: vi.fn() };

  it('shows assignee or Unassigned', () => {
    render(
      <TaskList
        tasks={[
          { ...task, assignee: 'Ana' },
          { ...task, id: 'x', title: 'B' },
        ]}
        {...props}
      />,
    );
    expect(screen.getByText('Assigned to Ana')).toBeInTheDocument();
    expect(screen.getByText('Unassigned')).toBeInTheDocument();
  });

  it('edits and clears assignee', async () => {
    const onAssigneeChange = vi.fn().mockResolvedValue(true);
    render(<TaskList tasks={[{ ...task, assignee: 'Ana' }]} {...props} onAssigneeChange={onAssigneeChange} />);
    const input = screen.getByLabelText(/Assignee for/);
    await userEvent.clear(input);
    await userEvent.type(input, 'Ben');
    await userEvent.tab();
    expect(onAssigneeChange).toHaveBeenLastCalledWith(task.id, 'Ben');
    await userEvent.clear(input);
    await userEvent.tab();
    expect(onAssigneeChange).toHaveBeenLastCalledWith(task.id, null);
  });

  it('restores the old value when the change is rejected', async () => {
    const onAssigneeChange = vi.fn().mockResolvedValue(false);
    render(<TaskList tasks={[{ ...task, assignee: 'Ana' }]} {...props} onAssigneeChange={onAssigneeChange} />);
    const input = screen.getByLabelText(/Assignee for/);
    await userEvent.clear(input);
    await userEvent.type(input, 'Bad');
    await userEvent.tab();
    await vi.waitFor(() => expect(input).toHaveValue('Ana'));
  });

  it('shows the no-match message', () => {
    render(<TaskList tasks={[]} assigneeFiltered {...props} />);
    expect(screen.getByText('No tasks match the assignee filter.')).toBeInTheDocument();
  });
});

describe('TaskList status empty message', () => {
  const noop = { onStatusChange: vi.fn(), onDueDateChange: vi.fn(), onDelete: vi.fn() };

  it.each([
    ['assignee', { assigneeFiltered: true }, 'No tasks match the assignee filter.'],
    ['tag', { tagFiltered: true }, 'No tasks have the selected tags.'],
    ['search', { searching: true }, 'No tasks match your search.'],
  ])('the %s message wins over the status message', (_name, filter, message) => {
    render(<TaskList tasks={[]} statusFiltered {...filter} {...noop} />);
    expect(screen.getByText(message)).toBeInTheDocument();
    expect(screen.queryByText('No tasks have this status.')).not.toBeInTheDocument();
  });

  it('shows the status message when only the status filters', () => {
    render(<TaskList tasks={[]} statusFiltered {...noop} />);
    expect(screen.getByText('No tasks have this status.')).toBeInTheDocument();
  });
});
