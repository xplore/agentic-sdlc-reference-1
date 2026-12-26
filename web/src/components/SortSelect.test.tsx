import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';
import { SortSelect } from './SortSelect';

describe('SortSelect', () => {
  it('offers newest first and due date', () => {
    render(<SortSelect value={undefined} onChange={() => {}} />);
    const select = screen.getByRole('combobox', { name: 'Sort by' });
    expect(select).toHaveValue('NEWEST');
    expect(screen.getByRole('option', { name: 'Newest first' })).toBeInTheDocument();
    expect(screen.getByRole('option', { name: 'Due date' })).toBeInTheDocument();
  });

  it('reports the chosen sort, undefined for newest first', async () => {
    const onChange = vi.fn();
    render(<SortSelect value="DUE_DATE" onChange={onChange} />);
    await userEvent.selectOptions(screen.getByRole('combobox', { name: 'Sort by' }), 'NEWEST');
    expect(onChange).toHaveBeenCalledWith(undefined);
  });
});
