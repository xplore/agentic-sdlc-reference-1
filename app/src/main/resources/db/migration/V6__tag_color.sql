ALTER TABLE tag ADD COLUMN color VARCHAR(16);

UPDATE tag
SET color = (ARRAY['blue','green','red','purple','orange','teal','pink','slate'])
    [get_byte(decode(md5(lower(name)), 'hex'), 0) % 8 + 1];

ALTER TABLE tag ALTER COLUMN color SET NOT NULL;
