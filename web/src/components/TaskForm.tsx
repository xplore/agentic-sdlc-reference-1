import { useState, type FormEvent } from 'react';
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

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (!title.trim()) return;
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
      <TagInput value={tags} onChange={setTags} />
      <button type="submit" disabled={busy || !title.trim()}>
        Add task
      </button>
    </form>
  );
}
