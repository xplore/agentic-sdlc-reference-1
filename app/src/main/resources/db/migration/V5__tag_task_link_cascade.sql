-- Deleting a tag removes it from every task (spec 012). The default name comes from V4's inline FK.
ALTER TABLE task_tag DROP CONSTRAINT task_tag_tag_id_fkey;
ALTER TABLE task_tag ADD CONSTRAINT task_tag_tag_id_fkey
    FOREIGN KEY (tag_id) REFERENCES tag (id) ON DELETE CASCADE;
