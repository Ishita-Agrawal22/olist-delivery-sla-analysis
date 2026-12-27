-- Data quality log: every check returns the number of failing rows,
-- how many rows were tested, and what the model does about it.
DROP TABLE IF EXISTS mart.dq_results;
CREATE TABLE mart.dq_results AS

-- Duplicates -----------------------------------------------------------------
SELECT 1 AS check_no, 'Duplicate' AS check_type, 'orders.order_id is unique' AS check_name,
       count(*) - count(DISTINCT order_id) AS failed_rows, count(*) AS tested_rows,
       'None needed' AS treatment
FROM raw.orders
UNION ALL
SELECT 2, 'Duplicate', 'order_items (order_id, order_item_id) is unique',
       count(*) - count(DISTINCT (order_id, order_item_id)), count(*), 'None needed'
FROM raw.order_items
UNION ALL
SELECT 3, 'Duplicate', 'order_reviews has one review per order',
       count(*) - count(DISTINCT order_id), count(*), 'Keep the latest answered review per order'
FROM raw.order_reviews
UNION ALL
SELECT 4, 'Duplicate', 'customers.customer_id is unique',
       count(*) - count(DISTINCT customer_id), count(*), 'None needed'
FROM raw.customers

-- Referential integrity ------------------------------------------------------
UNION ALL
SELECT 5, 'Referential integrity', 'Every order has a customer',
       count(*) FILTER (WHERE c.customer_id IS NULL), count(*), 'None needed'
FROM raw.orders o LEFT JOIN raw.customers c USING (customer_id)
UNION ALL
SELECT 6, 'Referential integrity', 'Every order has at least one item',
       count(*) FILTER (WHERE i.order_id IS NULL),
       count(*), 'Kept in order counts; no sales value (mostly unavailable or cancelled orders)'
FROM raw.orders o LEFT JOIN (SELECT DISTINCT order_id FROM raw.order_items) i USING (order_id)
UNION ALL
SELECT 7, 'Referential integrity', 'Every item has a known seller and product',
       count(*) FILTER (WHERE s.seller_id IS NULL OR p.product_id IS NULL), count(*), 'None needed'
FROM raw.order_items i
LEFT JOIN raw.sellers s USING (seller_id)
LEFT JOIN raw.products p USING (product_id)
UNION ALL
SELECT 8, 'Referential integrity', 'Every category has an English name',
       count(DISTINCT p.product_category_name) FILTER (WHERE t.product_category_name IS NULL),
       count(DISTINCT p.product_category_name), 'Fall back to the Portuguese name'
FROM raw.products p LEFT JOIN raw.category_translation t USING (product_category_name)

-- Nulls ----------------------------------------------------------------------
UNION ALL
SELECT 9, 'Null', 'Delivered orders have a delivery date',
       count(*) FILTER (WHERE order_delivered_customer_date IS NULL), count(*), 'Excluded from SLA metrics'
FROM raw.orders WHERE order_status = 'delivered'
UNION ALL
SELECT 10, 'Null', 'Products have a category',
       count(*) FILTER (WHERE product_category_name IS NULL), count(*), 'Labelled "unknown"'
FROM raw.products

-- Logic ----------------------------------------------------------------------
UNION ALL
SELECT 11, 'Logic', 'Carrier pickup is not after delivery',
       count(*) FILTER (WHERE order_delivered_carrier_date > order_delivered_customer_date), count(*),
       'Kept for on-time metrics; excluded from stage durations'
FROM raw.orders WHERE order_delivered_customer_date IS NOT NULL
UNION ALL
SELECT 12, 'Logic', 'Payment approval is not after carrier pickup',
       count(*) FILTER (WHERE order_approved_at > order_delivered_carrier_date), count(*),
       'Kept for on-time metrics; excluded from stage durations'
FROM raw.orders WHERE order_delivered_carrier_date IS NOT NULL

-- Reconciliation -------------------------------------------------------------
UNION ALL
SELECT 13, 'Reconciliation', 'Payments match items + freight (within 0.05)',
       count(*) FILTER (WHERE abs(p.paid - i.billed) > 0.05), count(*),
       'Item price is used as sales value, not payments'
FROM (SELECT order_id, sum(payment_value) AS paid FROM raw.order_payments GROUP BY 1) p
JOIN (SELECT order_id, sum(price + freight_value) AS billed FROM raw.order_items GROUP BY 1) i USING (order_id);

SELECT check_no, check_type, check_name, failed_rows, tested_rows,
       round(100.0 * failed_rows / nullif(tested_rows, 0), 2) AS failed_pct,
       treatment
FROM mart.dq_results
ORDER BY check_no;
