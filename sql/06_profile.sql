-- Data profile: one row per source column with its fill rate, distinct values and range.
-- Writes output/data_profile.csv. Run it before trusting a new extract.
CREATE TEMP TABLE profile (
    table_name text, column_no int, column_name text, data_type text,
    row_count bigint, null_count bigint, distinct_count bigint, min_value text, max_value text
);

DO $$
DECLARE c record;
BEGIN
    FOR c IN SELECT table_name, ordinal_position, column_name, data_type
             FROM information_schema.columns WHERE table_schema = 'raw'
    LOOP
        EXECUTE format(
            'INSERT INTO profile
             SELECT %1$L, %2$s, %3$L, %4$L, count(*), count(*) - count(%3$I), count(DISTINCT %3$I),
                    left(min(%3$I)::text, 40), left(max(%3$I)::text, 40)
             FROM raw.%1$I',
            c.table_name, c.ordinal_position, c.column_name, c.data_type);
    END LOOP;
END $$;

\copy (SELECT table_name, column_name, data_type, row_count, null_count, round(100.0 * null_count / row_count, 2) AS null_pct, distinct_count, min_value, max_value FROM profile ORDER BY table_name, column_no) TO 'output/data_profile.csv' WITH (FORMAT csv, HEADER true)
