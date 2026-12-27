-- Two slow queries, measured before and after. Results are in docs/query_tuning.md.
-- Run after run.sh:  psql -d olist -f sql/query_tuning.sql
-- Everything is rolled back, so the model is left as it was.
BEGIN;

\echo '== 1a. Latest review of each late order in March 2018: subquery runs once per order'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT f.order_id, f.days_late,
       (SELECT r.review_score FROM raw.order_reviews r
        WHERE r.order_id = f.order_id
        ORDER BY r.review_answer_timestamp DESC, r.review_id LIMIT 1) AS review_score
FROM mart.fact_orders f
WHERE f.is_late AND f.purchase_date BETWEEN '2018-03-01' AND '2018-03-31';

\echo '== 1b. Same rows: rank the reviews once, then join'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT f.order_id, f.days_late, r.review_score
FROM mart.fact_orders f
LEFT JOIN (SELECT DISTINCT ON (order_id) order_id, review_score
           FROM raw.order_reviews
           ORDER BY order_id, review_answer_timestamp DESC, review_id) r USING (order_id)
WHERE f.is_late AND f.purchase_date BETWEEN '2018-03-01' AND '2018-03-31';

\echo '== 1c. Original query with an index on the lookup column'
CREATE INDEX ON raw.order_reviews (order_id);
ANALYZE raw.order_reviews;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT f.order_id, f.days_late,
       (SELECT r.review_score FROM raw.order_reviews r
        WHERE r.order_id = f.order_id
        ORDER BY r.review_answer_timestamp DESC, r.review_id LIMIT 1) AS review_score
FROM mart.fact_orders f
WHERE f.is_late AND f.purchase_date BETWEEN '2018-03-01' AND '2018-03-31';

\echo '== 2a. One week of orders: a function on the date column'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT count(*), avg(review_score) FROM mart.fact_orders
WHERE to_char(purchase_date, 'IYYY-IW') = '2018-10';

CREATE INDEX ON mart.fact_orders (purchase_date);
ANALYZE mart.fact_orders;

\echo '== 2b. Index added, query unchanged: the function hides the column from the index'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT count(*), avg(review_score) FROM mart.fact_orders
WHERE to_char(purchase_date, 'IYYY-IW') = '2018-10';

\echo '== 2c. Index added, date range on the bare column'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT count(*), avg(review_score) FROM mart.fact_orders
WHERE purchase_date >= '2018-03-05' AND purchase_date < '2018-03-12';

ROLLBACK;
