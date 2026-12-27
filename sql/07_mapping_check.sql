-- Source-to-target checks. The build stops here if the mapping sheet and the model disagree,
-- or if rows or money are lost between the raw and mart layers.
CREATE TEMP TABLE mapping (target_table text, target_column text, source text, rule text);
\copy mapping FROM 'docs/source_to_target.csv' WITH (FORMAT csv, HEADER true)

CREATE TEMP VIEW mapping_gaps AS
SELECT coalesce(m.target_table, c.table_name)   AS target_table,
       coalesce(m.target_column, c.column_name) AS target_column,
       CASE WHEN m.target_column IS NULL THEN 'in the model, not in the mapping'
            ELSE 'in the mapping, not in the model' END AS problem
FROM mapping m
FULL JOIN (SELECT c.table_name, c.column_name
           FROM information_schema.columns c
           JOIN information_schema.tables t USING (table_schema, table_name)
           WHERE c.table_schema = 'mart' AND t.table_type = 'BASE TABLE'
             AND (c.table_name LIKE 'dim\_%' OR c.table_name LIKE 'fact\_%')) c
       ON (c.table_name, c.column_name) = (m.target_table, m.target_column)
WHERE m.target_column IS NULL OR c.column_name IS NULL;

CREATE TEMP TABLE source_vs_target AS
WITH src AS (
    SELECT order_id FROM raw.orders
    WHERE order_purchase_timestamp >= '2017-01-01' AND order_purchase_timestamp < '2018-09-01'
)
SELECT 'orders in the reporting window' AS measure,
       (SELECT count(*) FROM src)::numeric AS source,
       (SELECT count(*) FROM mart.fact_orders)::numeric AS target
UNION ALL
SELECT 'order lines', (SELECT count(*) FROM raw.order_items JOIN src USING (order_id)),
       (SELECT count(*) FROM mart.fact_order_items)
UNION ALL
SELECT 'item sales value', (SELECT sum(price) FROM raw.order_items JOIN src USING (order_id)),
       (SELECT sum(sales_value) FROM mart.fact_orders)
UNION ALL
SELECT 'freight value', (SELECT sum(freight_value) FROM raw.order_items JOIN src USING (order_id)),
       (SELECT sum(freight_value) FROM mart.fact_orders)
UNION ALL
SELECT 'customers', (SELECT count(*) FROM raw.customers), (SELECT count(*) FROM mart.dim_customer)
UNION ALL
SELECT 'sellers', (SELECT count(*) FROM raw.sellers), (SELECT count(*) FROM mart.dim_seller)
UNION ALL
SELECT 'products', (SELECT count(*) FROM raw.products), (SELECT count(*) FROM mart.dim_product);

SELECT *, target - source AS difference FROM source_vs_target;
TABLE mapping_gaps;

DO $$
BEGIN
    ASSERT NOT EXISTS (SELECT FROM mapping_gaps), 'docs/source_to_target.csv does not match the model';
    ASSERT NOT EXISTS (SELECT FROM source_vs_target WHERE source IS DISTINCT FROM target),
           'source and target totals differ';
END $$;
