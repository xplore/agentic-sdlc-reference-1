import { useEffect, useRef, useState } from 'react';
import { colourFor, TAG_COLOURS, TAG_TEXT } from '../tagColors';
import { GENERIC_ERROR, ProblemError, tagsApi, type TagSummary } from '../api/tags';

interface Props {
  onRenamed: (oldName: string, newName: string) => void;
  onDeleted: (name: string) => void;
  onColorChanged: () => void;
  onBack: () => void;
}

const messageOf = (e: unknown) => (e instanceof ProblemError ? e.message : GENERIC_ERROR);

export function TagManager({ onRenamed, onDeleted, onColorChanged, onBack }: Props) {
  const [tags, setTags] = useState<TagSummary[] | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [editing, setEditing] = useState<{ id: number; value: string } | null>(null);
  const [confirming, setConfirming] = useState<number | null>(null);
  const [rowErrors, setRowErrors] = useState<Record<number, string>>({});
  const [pending, setPending] = useState(false);
  // The ref blocks a second click in the same tick, before state has re-rendered.
  const inFlight = useRef(false);

  useEffect(() => {
    let cancelled = false;
    tagsApi
      .list()
      .then((loaded) => {
        if (!cancelled) setTags(loaded);
      })
      .catch((e: unknown) => {
        if (!cancelled) setLoadError(messageOf(e));
      });
    return () => {
      cancelled = true;
    };
  }, []);

  const setRowError = (id: number, message: string | null) =>
    setRowErrors((prev) => {
      const { [id]: _removed, ...rest } = prev;
      return message === null ? rest : { ...rest, [id]: message };
    });

  async function save(tag: TagSummary, value: string) {
    if (inFlight.current) return;
    inFlight.current = true;
    setPending(true);
    setRowError(tag.id, null);
    try {
      const updated = await tagsApi.rename(tag.id, value);
      setTags((prev) => prev && prev.map((t) => (t.id === tag.id ? updated : t)));
      setEditing(null);
      if (updated.name !== tag.name) onRenamed(tag.name, updated.name);
    } catch (e) {
      setRowError(tag.id, messageOf(e));
    } finally {
      inFlight.current = false;
      setPending(false);
    }
  }

  async function pickColour(tag: TagSummary, color: string) {
    setRowError(tag.id, null);
    try {
      const updated = await tagsApi.changeColor(tag.id, color);
      setTags((prev) => prev && prev.map((t) => (t.id === tag.id ? updated : t)));
      onColorChanged();
    } catch (e) {
      setRowError(tag.id, messageOf(e));
    }
  }

  async function confirmDelete(tag: TagSummary) {
    if (inFlight.current) return;
    inFlight.current = true;
    setPending(true);
    setRowError(tag.id, null);
    try {
      await tagsApi.remove(tag.id);
      setTags((prev) => prev && prev.filter((t) => t.id !== tag.id));
      setConfirming(null);
      onDeleted(tag.name);
    } catch (e) {
      setRowError(tag.id, messageOf(e));
    } finally {
      inFlight.current = false;
      setPending(false);
    }
  }

  const plural = (n: number) => `${n} ${n === 1 ? 'task' : 'tasks'}`;

  return (
    <section aria-label="Manage tags">
      <h2>Manage tags</h2>
      <button type="button" onClick={onBack}>
        Back to tasks
      </button>
      {loadError && (
        <p role="alert" className="error">
          {loadError}
        </p>
      )}
      {tags === null && !loadError && <p>Loading…</p>}
      {tags !== null && tags.length === 0 && <p>No tags yet.</p>}
      {tags !== null && tags.length > 0 && (
        <ul>
          {tags.map((tag) => (
            <li key={tag.id}>
              {editing?.id === tag.id ? (
                <>
                  <input
                    aria-label={`New name for ${tag.name}`}
                    value={editing.value}
                    onChange={(e) => setEditing({ id: tag.id, value: e.target.value })}
                  />
                  <button type="button" disabled={pending} onClick={() => void save(tag, editing.value)}>
                    Save
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setEditing(null);
                      setRowError(tag.id, null);
                    }}
                  >
                    Cancel
                  </button>
                </>
              ) : (
                <>
                  <span
                    className="tag"
                    data-testid={`chip-${tag.id}`}
                    style={{ backgroundColor: colourFor(tag.color).hex, color: TAG_TEXT }}
                  >
                    {tag.name}
                  </span>{' '}
                  <span>({plural(tag.taskCount)})</span>
                  <button
                    type="button"
                    aria-label={`Rename ${tag.name}`}
                    onClick={() => {
                      setEditing({ id: tag.id, value: tag.name });
                      setConfirming(null);
                      setRowError(tag.id, null);
                    }}
                  >
                    Rename
                  </button>
                  <button
                    type="button"
                    aria-label={`Delete ${tag.name}`}
                    onClick={() => {
                      setConfirming(tag.id);
                      setEditing(null);
                      setRowError(tag.id, null);
                    }}
                  >
                    Delete
                  </button>
                </>
              )}
              <div role="group" aria-label={`Colour for ${tag.name}`}>
                {TAG_COLOURS.map((c) => (
                  <button
                    key={c.key}
                    type="button"
                    className="swatch"
                    aria-label={c.label}
                    aria-pressed={colourFor(tag.color).key === c.key}
                    style={{ backgroundColor: c.hex }}
                    onClick={() => void pickColour(tag, c.key)}
                  />
                ))}
              </div>
              {confirming === tag.id && (
                <div role="alertdialog" aria-label={`Confirm delete ${tag.name}`}>
                  <p>
                    Delete tag "{tag.name}"? It is used by {plural(tag.taskCount)}.
                  </p>
                  <button type="button" disabled={pending} onClick={() => void confirmDelete(tag)}>
                    Confirm delete
                  </button>
                  <button type="button" onClick={() => setConfirming(null)}>
                    Cancel delete
                  </button>
                </div>
              )}
              {rowErrors[tag.id] && (
                <p role="alert" className="error">
                  {rowErrors[tag.id]}
                </p>
              )}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
