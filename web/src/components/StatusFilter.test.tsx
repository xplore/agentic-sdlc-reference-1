import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';
import { StatusFilter } from './StatusFilter';
import type { TaskStatus } from '../api/tasks';

function renderFilter(value: TaskStatus | undefined = undefined) {
  const onChange = vi.fn();
  render(<StatusFilter value={value} onChange={onChange} />);
  return { onChange, select: screen.getByRole('combobox', { name: 'Status' }) as HTMLSelectElement };
}

describe('StatusFilter', () => {
  it('offers all statuses, to do, in progress and done, in that order', () => {
    const { select } = renderFilter();
    const options = Array.from(select.options).map((o) => [o.value, o.textContent]);
    expect(options).toEqual([
      ['ALL', 'All statuses'],
      ['TODO', 'To do'],
      ['IN_PROGRESS', 'In progress'],
      ['DONE', 'Done'],
    ]);
  });

  it('shows all statuses when no status is chosen', () => {
    expect(renderFilter().select.value).toBe('ALL');
  });

  it('shows the chosen status', () => {
    expect(renderFilter('IN_PROGRESS').select.value).toBe('IN_PROGRESS');
  });

  it.each<TaskStatus>(['TODO', 'IN_PROGRESS', 'DONE'])('reports %s when it is chosen', async (status) => {
    const { onChange, select } = renderFilter();
    await userEvent.selectOptions(select, status);
    expect(onChange).toHaveBeenCalledExactlyOnceWith(status);
  });

  it('reports undefined when all statuses is chosen', async () => {
    const { onChange, select } = renderFilter('DONE');
    await userEvent.selectOptions(select, 'ALL');
    expect(onChange).toHaveBeenCalledExactlyOnceWith(undefined);
  });
});
