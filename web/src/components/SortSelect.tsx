import type { TaskSort } from '../api/tasks';

interface Props {
  value: TaskSort | undefined;
  onChange: (sort: TaskSort | undefined) => void;
}

export function SortSelect({ value, onChange }: Props) {
  return (
    <label className="sort-select">
      Sort by
      <select
        value={value ?? 'NEWEST'}
        onChange={(e) => onChange(e.target.value === 'DUE_DATE' ? 'DUE_DATE' : undefined)}
      >
        <option value="NEWEST">Newest first</option>
        <option value="DUE_DATE">Due date</option>
      </select>
    </label>
  );
}
