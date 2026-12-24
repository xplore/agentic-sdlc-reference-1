ALTER TABLE tag ADD COLUMN color VARCHAR(16);

UPDATE tag
SET color = (ARRAY['blue','green','red','purple','orange','teal','pink','slate'])
    [get_byte(sha256(convert_to(lower(name), 'UTF8')), 0) % 8 + 1];

ALTER TABLE tag ALTER COLUMN color SET NOT NULL;
