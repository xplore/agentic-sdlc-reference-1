import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { tagsApi, type TagSummary } from '../api/tags';
import { TagInput } from './TagInput';

const tag = (id: number, name: string): TagSummary => ({ id, name, taskCount: 1, color: 'blue' });

function Harness({ onSubmit }: { onSubmit?: () => void }) {
  const [tags, setTags] = useState<string[]>([]);
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        onSubmit?.();
      }}
    >
      <TagInput value={tags} onChange={setTags} />
      <button type="submit">Add task</button>
      <output aria-label="chosen">{tags.join('|')}</output>
    </form>
  );
}

const chosen = () => screen.getByLabelText('chosen').textContent;

afterEach(() => vi.restoreAllMocks());

describe('TagInput', () => {
  it('reportsTypedTextThroughOnTextChange', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
    const onTextChange = vi.fn();
    render(<TagInput value={[]} onChange={() => {}} onTextChange={onTextChange} />);
    const input = screen.getByRole('combobox');
    await userEvent.type(input, 'ab');
    expect(onTextChange).toHaveBeenLastCalledWith('ab');
    await userEvent.clear(input);
    expect(onTextChange).toHaveBeenLastCalledWith('');
  });

  it('debouncesAndShowsSuggestions', async () => {
    const suggest = vi.spyOn(tagsApi, 'suggest').mockResolvedValue([tag(1, 'backend')]);
    render(<Harness />);
    await userEvent.type(screen.getByRole('combobox'), 'ba');
    expect(await screen.findByRole('option', { name: 'backend' })).toBeInTheDocument();
    expect(suggest).toHaveBeenCalledTimes(1);
    expect(suggest.mock.calls[0][0]).toBe('ba');
  });

  it('ignoresStaleResponse', async () => {
    let resolveFirst: (v: TagSummary[]) => void = () => {};
    vi.spyOn(tagsApi, 'suggest')
      .mockImplementationOnce(() => new Promise((r) => (resolveFirst = r)))
      .mockResolvedValue([tag(2, 'bar')]);
    render(<Harness />);
    const input = screen.getByRole('combobox');
    await userEvent.type(input, 'b');
    await waitFor(() => expect(tagsApi.suggest).toHaveBeenCalledTimes(1));
    await userEvent.type(input, 'a');
    expect(await screen.findByRole('option', { name: 'bar' })).toBeInTheDocument();
    resolveFirst([tag(1, 'stale')]);
    await Promise.resolve();
    expect(screen.queryByRole('option', { name: 'stale' })).not.toBeInTheDocument();
  });

  it('enterDuringDebounceAddsTypedTextNotStaleSuggestion', async () => {
    vi.spyOn(tagsApi, 'suggest')
      .mockResolvedValueOnce([tag(1, 'backend')])
      .mockResolvedValue([]);
    render(<Harness />);
    const input = screen.getByRole('combobox');
    await userEvent.type(input, 'ba');
    await screen.findByRole('option', { name: 'backend' });
    await userEvent.keyboard('{ArrowDown}');
    await userEvent.type(input, 'x{Enter}');
    expect(chosen()).toBe('bax');
  });

  it('fetchFailureKeepsInputUsable', async () => {
    vi.spyOn(tagsApi, 'suggest').mockRejectedValue(new Error('boom'));
    render(<Harness />);
    const input = screen.getByRole('combobox');
    await userEvent.type(input, 'ba');
    await waitFor(() => expect(tagsApi.suggest).toHaveBeenCalled());
    expect(screen.queryByRole('option')).not.toBeInTheDocument();
    await userEvent.type(input, '{Enter}');
    expect(chosen()).toBe('ba');
  });

  it('exposesComboboxRoles', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([tag(1, 'backend'), tag(2, 'bar')]);
    render(<Harness />);
    const input = screen.getByRole('combobox');
    expect(input).toHaveAttribute('aria-expanded', 'false');
    await userEvent.type(input, 'ba');
    await screen.findAllByRole('option');
    expect(input).toHaveAttribute('aria-expanded', 'true');
    expect(input).toHaveAttribute('aria-controls', screen.getByRole('listbox').id);
    await userEvent.keyboard('{ArrowDown}');
    expect(input).toHaveAttribute('aria-activedescendant', screen.getAllByRole('option')[0].id);
    expect(screen.getByText('2 suggestions available')).toBeInTheDocument();
  });

  it('arrowKeysMoveAndEnterSelects', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([tag(1, 'backend'), tag(2, 'bar')]);
    render(<Harness />);
    await userEvent.type(screen.getByRole('combobox'), 'ba');
    await screen.findAllByRole('option');
    await userEvent.keyboard('{ArrowUp}'); // wraps to last
    expect(screen.getAllByRole('option')[1]).toHaveAttribute('aria-selected', 'true');
    await userEvent.keyboard('{ArrowDown}'); // wraps to first
    expect(screen.getAllByRole('option')[0]).toHaveAttribute('aria-selected', 'true');
    await userEvent.keyboard('{Enter}');
    expect(chosen()).toBe('backend');
  });

  it('escapeClosesKeepsText', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([tag(1, 'backend')]);
    render(<Harness />);
    const input = screen.getByRole('combobox');
    await userEvent.type(input, 'ba');
    await screen.findByRole('option');
    await userEvent.keyboard('{Escape}');
    expect(screen.queryByRole('option')).not.toBeInTheDocument();
    expect(input).toHaveValue('ba');
  });

  it('blurClosesSuggestionsAndKeepsText', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([tag(1, 'backend')]);
    render(<Harness />);
    const input = screen.getByRole('combobox');
    await userEvent.type(input, 'ba');
    await screen.findByRole('option');
    await userEvent.tab();
    expect(screen.queryByRole('option')).not.toBeInTheDocument();
    expect(input).toHaveAttribute('aria-expanded', 'false');
    expect(input).toHaveValue('ba');
  });

  it('mouseDownOnSuggestionStillAddsTag', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([tag(1, 'backend')]);
    render(<Harness />);
    const input = screen.getByRole('combobox');
    await userEvent.type(input, 'ba');
    const option = await screen.findByRole('option');
    expect(fireEvent.mouseDown(option)).toBe(false); // default prevented, so focus stays
    expect(chosen()).toBe('backend');
  });

  it('lateSuggestionsAfterBlurStayClosed', async () => {
    let resolve: (v: TagSummary[]) => void = () => {};
    vi.spyOn(tagsApi, 'suggest').mockImplementation(() => new Promise((r) => (resolve = r)));
    render(<Harness />);
    await userEvent.type(screen.getByRole('combobox'), 'ba');
    await waitFor(() => expect(tagsApi.suggest).toHaveBeenCalledTimes(1));
    await userEvent.tab();
    await act(async () => resolve([tag(1, 'backend')]));
    expect(screen.queryByRole('option')).not.toBeInTheDocument();
  });

  it('suggestionsWorkAgainAfterRefocus', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([tag(1, 'backend')]);
    render(<Harness />);
    const input = screen.getByRole('combobox');
    await userEvent.type(input, 'ba');
    await screen.findByRole('option');
    await userEvent.tab();
    expect(screen.queryByRole('option')).not.toBeInTheDocument();
    await userEvent.type(input, 'c');
    expect(await screen.findByRole('option', { name: 'backend' })).toBeInTheDocument();
  });

  it('tabAddsNothing', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([tag(1, 'backend')]);
    render(<Harness />);
    await userEvent.type(screen.getByRole('combobox'), 'ba');
    await screen.findByRole('option');
    await userEvent.keyboard('{ArrowDown}{Tab}');
    expect(chosen()).toBe('');
    expect(screen.getByRole('button', { name: 'Add task' })).toHaveFocus();
  });

  it('enterAddsFreeText and comma adds too', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
    render(<Harness />);
    const input = screen.getByRole('combobox');
    await userEvent.type(input, '  new  {Enter}');
    await userEvent.type(input, 'other,');
    expect(chosen()).toBe('new|other');
    expect(input).toHaveValue('');
  });

  it('enterDoesNotSubmitForm', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
    const onSubmit = vi.fn();
    render(<Harness onSubmit={onSubmit} />);
    await userEvent.type(screen.getByRole('combobox'), 'x{Enter}');
    expect(onSubmit).not.toHaveBeenCalled();
  });

  it('noDuplicatesIgnoringCase', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
    render(<Harness />);
    await userEvent.type(screen.getByRole('combobox'), 'Api{Enter}api{Enter}');
    expect(chosen()).toBe('Api');
  });

  it('limitsToTen', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
    render(<Harness />);
    const input = screen.getByRole('combobox');
    for (let i = 0; i < 10; i++) await userEvent.type(input, `t${i}{Enter}`);
    await userEvent.type(input, 'extra{Enter}');
    expect(screen.getByRole('alert')).toHaveTextContent('at most 10');
    expect(chosen().split('|')).toHaveLength(10);
  });

  it('rejectsInvalidNames', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
    render(<Harness />);
    const input = screen.getByRole('combobox');
    await userEvent.type(input, ',');
    await userEvent.type(input, `${'x'.repeat(31)}{Enter}`);
    expect(screen.getByRole('alert')).toHaveTextContent('at most 30');
    expect(chosen()).toBe('');
  });

  it('backspaceRemovesLast', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
    render(<Harness />);
    await userEvent.type(screen.getByRole('combobox'), 'a{Enter}b{Enter}{Backspace}');
    expect(chosen()).toBe('a');
  });

  it('removeButtonRemovesChip', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([]);
    render(<Harness />);
    await userEvent.type(screen.getByRole('combobox'), 'a{Enter}b{Enter}');
    await userEvent.click(screen.getByRole('button', { name: 'Remove a' }));
    expect(chosen()).toBe('b');
  });

  it('keyboardOnlyFlow', async () => {
    vi.spyOn(tagsApi, 'suggest').mockResolvedValue([tag(1, 'backend')]);
    const onSubmit = vi.fn();
    render(<Harness onSubmit={onSubmit} />);
    await userEvent.type(screen.getByRole('combobox'), 'ba');
    await screen.findByRole('option');
    await userEvent.keyboard('{ArrowDown}{Enter}{Tab}{Enter}');
    expect(onSubmit).toHaveBeenCalled();
    expect(chosen()).toBe('backend');
  });
});
