ALTER TABLE task ADD COLUMN assignee VARCHAR(40);

CREATE INDEX idx_task_assignee_lower ON task (lower(assignee));
