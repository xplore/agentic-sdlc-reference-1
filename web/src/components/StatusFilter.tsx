import { STATUS_LABEL, TASK_STATUSES, type TaskStatus } from '../api/tasks';

interface Props {
  value: TaskStatus | undefined;
  onChange: (status: TaskStatus | undefined) => void;
}

export function StatusFilter({ value, onChange }: Props) {
  return (
    <label className="status-filter">
      Status
      <select value={value ?? 'ALL'} onChange={(e) => onChange(TASK_STATUSES.find((s) => s === e.target.value))}>
        <option value="ALL">All statuses</option>
        {TASK_STATUSES.map((s) => (
          <option key={s} value={s}>
            {STATUS_LABEL[s]}
          </option>
        ))}
      </select>
    </label>
  );
}
