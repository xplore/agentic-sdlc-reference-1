interface Props {
  tags: string[];
  onClear: () => void;
}

export function TagFilterBar({ tags, onClear }: Props) {
  if (tags.length === 0) return null;
  return (
    <div className="tag-filter" role="group" aria-label="Tag filter">
      <span>Filtered by:</span>
      {tags.map((name) => (
        <span key={name} className="tag-active">
          {name}
        </span>
      ))}
      <button type="button" onClick={onClear}>
        Clear tag filter
      </button>
    </div>
  );
}
