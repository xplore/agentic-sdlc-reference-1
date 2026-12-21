import { useState, type FormEvent } from 'react';
import type { NewTask } from '../api/tasks';

interface Props {
  onCreate: (task: NewTask) => Promise<void>;
}

export function TaskForm({ onCreate }: Props) {
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [busy, setBusy] = useState(false);

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (!title.trim()) return;
    setBusy(true);
    try {
      await onCreate({ title: title.trim(), description: description.trim() || undefined });
      setTitle('');
      setDescription('');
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
      <button type="submit" disabled={busy || !title.trim()}>
        Add task
      </button>
    </form>
  );
}
