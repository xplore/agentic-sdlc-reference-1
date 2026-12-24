import type { ButtonHTMLAttributes } from 'react';
import { colourFor, TAG_TEXT } from '../tagColors';

interface Props extends Omit<ButtonHTMLAttributes<HTMLButtonElement>, 'color'> {
  name: string;
  color?: string;
}

/** A tag as a coloured chip. The name is always text, so colour is never the only signal. */
export function TagChip({ name, color, ...rest }: Props) {
  return (
    <button type="button" className="tag" style={{ backgroundColor: colourFor(color).hex, color: TAG_TEXT }} {...rest}>
      {name}
    </button>
  );
}
