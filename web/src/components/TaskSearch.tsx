interface Props {
  value: string;
  onChange: (value: string) => void;
}

export function TaskSearch({ value, onChange }: Props) {
  return (
    <input
      type="search"
      aria-label="Search tasks"
      placeholder="Search tasks"
      value={value}
      onChange={(e) => onChange(e.target.value)}
    />
  );
}
