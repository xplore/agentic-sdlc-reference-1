CREATE TABLE task_status_history (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    task_id     UUID        NOT NULL REFERENCES task (id) ON DELETE CASCADE,
    from_status VARCHAR(20),
    to_status   VARCHAR(20) NOT NULL,
    changed_at  TIMESTAMPTZ NOT NULL
);

CREATE INDEX idx_task_status_history_task ON task_status_history (task_id, changed_at, id);

-- Earlier changes are unknowable, so each existing task gets only its creation entry.
INSERT INTO task_status_history (task_id, from_status, to_status, changed_at)
SELECT id, NULL, status, created_at FROM task ORDER BY created_at;
