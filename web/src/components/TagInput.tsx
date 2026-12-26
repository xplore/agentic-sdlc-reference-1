import { forwardRef, useEffect, useId, useRef, useState, type KeyboardEvent } from 'react';
import { tagsApi, type TagSummary } from '../api/tags';
import { TagChip } from './TagChip';

const MAX_TAGS = 10;
const MAX_NAME = 30;
const DEBOUNCE_MS = 200;

interface Props {
  value: string[];
  onChange: (tags: string[]) => void;
  /** Reports the text typed but not yet added (changes on typing, adding and clearing). */
  onTextChange?: (text: string) => void;
}

const length = (s: string) => [...s].length;

/** Tag entry with suggestions from existing tags (ARIA combobox, keyboard friendly). */
export const TagInput = forwardRef<HTMLInputElement, Props>(function TagInput({ value, onChange, onTextChange }, ref) {
  const [text, setText] = useState('');
  const [suggestions, setSuggestions] = useState<TagSummary[]>([]);
  const [open, setOpen] = useState(false);
  const [active, setActive] = useState(-1);
  const [error, setError] = useState('');
  const listId = useId();
  const requestId = useRef(0);
  const valueRef = useRef(value);
  const focused = useRef(false);

  useEffect(() => {
    valueRef.current = value;
  });

  const onTextChangeRef = useRef(onTextChange);
  useEffect(() => {
    onTextChangeRef.current = onTextChange;
  });
  useEffect(() => {
    onTextChangeRef.current?.(text);
  }, [text]);

  useEffect(() => {
    const prefix = text.trim();
    const id = ++requestId.current;
    if (!prefix || length(prefix) > MAX_NAME) return;
    const controller = new AbortController();
    const timer = setTimeout(() => {
      tagsApi
        .suggest(prefix, controller.signal)
        .then((found) => {
          if (id !== requestId.current) return; // stale response
          const chosen = new Set(valueRef.current.map((t) => t.toLowerCase()));
          const fresh = found.filter((t) => !chosen.has(t.name.toLowerCase()));
          setSuggestions(fresh);
          setActive(-1);
          // A late response must not reopen the list after focus has left the field.
          setOpen(fresh.length > 0 && focused.current);
        })
        .catch(() => {
          if (id === requestId.current) setOpen(false);
        });
    }, DEBOUNCE_MS);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [text]);

  function add(raw: string) {
    const name = raw.trim();
    if (!name) {
      setError('Tag name must not be blank.');
      return;
    }
    if (length(name) > MAX_NAME) {
      setError(`Tag name must be at most ${MAX_NAME} characters.`);
      return;
    }
    // eslint-disable-next-line no-control-regex
    if (/[\u0000-\u001f\u007f-\u009f]/.test(name)) {
      setError('Tag name must not contain control characters.');
      return;
    }
    if (value.some((t) => t.toLowerCase() === name.toLowerCase())) {
      setText('');
      setOpen(false);
      setError('');
      return;
    }
    if (value.length >= MAX_TAGS) {
      setError(`A task can have at most ${MAX_TAGS} tags.`);
      return;
    }
    onChange([...value, name]);
    setText('');
    setOpen(false);
    setActive(-1);
    setError('');
  }

  function onKeyDown(e: KeyboardEvent<HTMLInputElement>) {
    if ((e.key === 'ArrowDown' || e.key === 'ArrowUp') && open && suggestions.length) {
      e.preventDefault();
      const n = suggestions.length;
      setActive((i) => (e.key === 'ArrowDown' ? (i + 1) % n : i <= 0 ? n - 1 : i - 1));
    } else if (e.key === 'Enter') {
      if (open && active >= 0) {
        e.preventDefault();
        add(suggestions[active].name);
      } else if (text) {
        e.preventDefault();
        add(text);
      }
    } else if (e.key === ',') {
      e.preventDefault();
      if (text.trim()) add(text);
    } else if (e.key === 'Escape') {
      if (open) e.preventDefault();
      setOpen(false);
    } else if (e.key === 'Backspace' && !text && value.length) {
      onChange(value.slice(0, -1));
    }
  }

  const showList = open && text.trim() !== '' && suggestions.length > 0;

  return (
    <div className="tag-input">
      {value.map((name) => (
        <TagChip
          key={name.toLowerCase()}
          name={`${name} ×`}
          aria-label={`Remove ${name}`}
          onClick={() => onChange(value.filter((t) => t !== name))}
        />
      ))}
      <input
        ref={ref}
        role="combobox"
        aria-label="Tags"
        placeholder="Tags (optional)"
        aria-autocomplete="list"
        aria-expanded={showList}
        aria-controls={listId}
        aria-activedescendant={showList && active >= 0 ? `${listId}-${active}` : undefined}
        value={text}
        onChange={(e) => {
          setText(e.target.value);
          // Old suggestions belong to the old text; drop them until the new fetch lands.
          setSuggestions([]);
          setActive(-1);
          setOpen(false);
          setError('');
        }}
        onKeyDown={onKeyDown}
        onFocus={() => {
          focused.current = true;
        }}
        onBlur={() => {
          focused.current = false;
          setOpen(false);
          setActive(-1);
        }}
      />
      <ul id={listId} role="listbox" aria-label="Tag suggestions" className="tag-suggestions" hidden={!showList}>
        {showList &&
          suggestions.map((s, i) => (
            <li
              key={s.id}
              id={`${listId}-${i}`}
              role="option"
              aria-selected={i === active}
              onMouseDown={(e) => {
                e.preventDefault();
                add(s.name);
              }}
            >
              {s.name}
            </li>
          ))}
      </ul>
      <span className="visually-hidden" aria-live="polite">
        {showList ? `${suggestions.length} suggestion${suggestions.length === 1 ? '' : 's'} available` : ''}
      </span>
      {error && (
        <span role="alert" className="tag-input-error">
          {error}
        </span>
      )}
    </div>
  );
});
