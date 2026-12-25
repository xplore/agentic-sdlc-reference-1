interface Props {
  text: string;
  unassigned: boolean;
  onTextChange: (text: string) => void;
  onUnassignedChange: (unassigned: boolean) => void;
}

export function AssigneeFilter({ text, unassigned, onTextChange, onUnassignedChange }: Props) {
  return (
    <div className="assignee-filter">
      <input
        aria-label="Filter by assignee"
        placeholder="Filter by assignee"
        value={text}
        maxLength={40}
        disabled={unassigned}
        onChange={(e) => onTextChange(e.target.value)}
      />
      <label>
        <input type="checkbox" checked={unassigned} onChange={(e) => onUnassignedChange(e.target.checked)} />
        Unassigned
      </label>
    </div>
  );
}
