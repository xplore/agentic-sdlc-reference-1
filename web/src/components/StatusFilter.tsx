import { STATUS_LABEL, TASK_STATUSES, type TaskStatus } from '../api/tasks';

interface Props {
  value: TaskStatus | undefined;
  onChange: (status: TaskStatus | undefined) => void;
}

export function StatusFilter({ value, onChange }: Props) {
  // The label is a sibling (not a wrapper) so the select's option text does not leak into its accessible name.
  return (
    <div className="status-filter">
      <label htmlFor="status-filter-select">Status</label>
      <select
        id="status-filter-select"
        value={value ?? 'ALL'}
        onChange={(e) => onChange(TASK_STATUSES.find((s) => s === e.target.value))}
      >
        <option value="ALL">All statuses</option>
        {TASK_STATUSES.map((s) => (
          <option key={s} value={s}>
            {STATUS_LABEL[s]}
          </option>
        ))}
      </select>
    </div>
  );
}
