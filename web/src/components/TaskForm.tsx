import { useRef, useState, type FormEvent } from 'react';
import type { NewTask } from '../api/tasks';
import { TagInput } from './TagInput';

interface Props {
  onCreate: (task: NewTask) => Promise<boolean>;
}

export function TaskForm({ onCreate }: Props) {
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [dueDate, setDueDate] = useState('');
  const [assignee, setAssignee] = useState('');
  const [tags, setTags] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);

  const [pendingText, setPendingText] = useState('');
  const [showPending, setShowPending] = useState(false);
  const tagInputRef = useRef<HTMLInputElement>(null);

  function changeTagText(text: string) {
    setPendingText(text);
    if (!text.trim()) setShowPending(false);
  }

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (!title.trim()) return;
    // Text typed but not added would be lost, so block instead of creating without it.
    if (pendingText.trim()) {
      setShowPending(true);
      tagInputRef.current?.focus();
      return;
    }
    setBusy(true);
    try {
      const created = await onCreate({
        title: title.trim(),
        description: description.trim() || undefined,
        dueDate: dueDate || undefined,
        tags: tags.length ? tags : undefined,
        assignee: assignee.trim() || null,
      });
      if (created) {
        setTitle('');
        setDescription('');
        setDueDate('');
        setTags([]);
        setAssignee('');
      }
    } finally {
      setBusy(false);
    }
  }

  return (
    <form className="task-form" onSubmit={submit} aria-label="New task">
      <input
        aria-label="Title"
        placeholder="What needs doing?"
        value={title}
        maxLength={200}
        onChange={(e) => setTitle(e.target.value)}
      />
      <input
        aria-label="Description"
        placeholder="Details (optional)"
        value={description}
        maxLength={2000}
        onChange={(e) => setDescription(e.target.value)}
      />
      <input type="date" aria-label="Due date" value={dueDate} onChange={(e) => setDueDate(e.target.value)} />
      <input
        aria-label="Assignee"
        placeholder="Assignee (optional)"
        value={assignee}
        maxLength={40}
        onChange={(e) => setAssignee(e.target.value)}
      />
      <TagInput ref={tagInputRef} value={tags} onChange={setTags} onTextChange={changeTagText} />
      {showPending && pendingText.trim() && (
        <p role="alert" className="error">
          {`Press Enter to add "${pendingText.trim()}", or clear it, before you add the task.`}
        </p>
      )}
      <button type="submit" disabled={busy || !title.trim()}>
        Add task
      </button>
    </form>
  );
}
