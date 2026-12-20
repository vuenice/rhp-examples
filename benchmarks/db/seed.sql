-- Seed 10,000 rows into world table idempotently
TRUNCATE TABLE world;
INSERT INTO world (id, randomnumber)
SELECT g, (floor(random() * 10000) + 1)::int
FROM generate_series(1, 10000) AS g;
