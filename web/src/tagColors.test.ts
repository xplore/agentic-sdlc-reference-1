import { describe, expect, it } from 'vitest';
import { colourFor, TAG_COLOURS, TAG_TEXT } from './tagColors';

const channel = (v: number) => {
  const s = v / 255;
  return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
};
const luminance = (hex: string) => {
  const n = parseInt(hex.slice(1), 16);
  return 0.2126 * channel((n >> 16) & 255) + 0.7152 * channel((n >> 8) & 255) + 0.0722 * channel(n & 255);
};
const contrast = (a: string, b: string) => {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
};

describe('tagColors', () => {
  it('everyColourHasAaContrastWithWhite', () => {
    expect(TAG_COLOURS.map((c) => c.key)).toEqual([
      'blue',
      'green',
      'red',
      'purple',
      'orange',
      'teal',
      'pink',
      'slate',
    ]);
    for (const c of TAG_COLOURS) expect(contrast(c.hex, TAG_TEXT)).toBeGreaterThanOrEqual(4.5);
  });

  it('falls back to slate for unknown keys', () => {
    expect(colourFor('nope').key).toBe('slate');
    expect(colourFor(undefined).key).toBe('slate');
    expect(colourFor('teal').hex).toBe('#0F766E');
  });
});
