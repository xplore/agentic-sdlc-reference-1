import { render, screen } from '@testing-library/react';
import { describe, expect, it } from 'vitest';
import { TagChip } from './TagChip';

describe('TagChip', () => {
  it('showsNameAndColour', () => {
    render(<TagChip name="Backend" color="teal" />);
    const chip = screen.getByRole('button', { name: 'Backend' });
    expect(chip).toHaveStyle({ backgroundColor: '#0F766E', color: '#FFFFFF' });
    expect(chip).toHaveTextContent('Backend');
  });

  it('uses slate for an unknown colour', () => {
    render(<TagChip name="x" color="mauve" />);
    expect(screen.getByRole('button', { name: 'x' })).toHaveStyle({ backgroundColor: '#475569' });
  });
});
