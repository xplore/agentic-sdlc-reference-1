export interface TagColour {
  key: string;
  label: string;
  hex: string;
}

/** Chip text is always white; every hex below has at least 4.5:1 contrast with it (WCAG AA). */
export const TAG_TEXT = '#FFFFFF';

export const TAG_COLOURS: readonly TagColour[] = [
  { key: 'blue', label: 'Blue', hex: '#1D4ED8' },
  { key: 'green', label: 'Green', hex: '#15803D' },
  { key: 'red', label: 'Red', hex: '#B91C1C' },
  { key: 'purple', label: 'Purple', hex: '#7E22CE' },
  { key: 'orange', label: 'Orange', hex: '#C2410C' },
  { key: 'teal', label: 'Teal', hex: '#0F766E' },
  { key: 'pink', label: 'Pink', hex: '#BE185D' },
  { key: 'slate', label: 'Slate', hex: '#475569' },
];

/** Unknown keys from the server fall back to slate. */
export function colourFor(key: string | undefined): TagColour {
  return TAG_COLOURS.find((c) => c.key === key) ?? TAG_COLOURS[TAG_COLOURS.length - 1];
}
