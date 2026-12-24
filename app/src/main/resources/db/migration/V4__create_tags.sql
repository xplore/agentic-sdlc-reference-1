CREATE TABLE tag (
    id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(30) NOT NULL
);

CREATE UNIQUE INDEX ux_tag_name_lower ON tag (lower(name));

CREATE TABLE task_tag (
    task_id UUID   NOT NULL REFERENCES task (id) ON DELETE CASCADE,
    tag_id  BIGINT NOT NULL REFERENCES tag (id),
    PRIMARY KEY (task_id, tag_id)
);

CREATE INDEX idx_task_tag_tag ON task_tag (tag_id);
