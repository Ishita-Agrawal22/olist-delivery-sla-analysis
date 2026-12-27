# Query tuning

Measured with `EXPLAIN (ANALYZE, BUFFERS)` on PostgreSQL 16, using `sql/query_tuning.sql`. Times are the middle of three runs on a 4-core Linux machine. Each version of a query returns the same rows.

## 1. Latest review for each late order in March 2018 (1,328 orders)

| Version | Time | What PostgreSQL did |
|---|---|---|
| Subquery in the `SELECT` list | 5,567 ms | Read the whole review table once per order, 1,328 times |
| `DISTINCT ON`, then join | 134 ms | Read the review table once |
| Original query with an index on `order_reviews (order_id)` | 18 ms | 1,328 index lookups |

The index is fastest here because the report needs few orders. The rewrite needs no index and reads the table once however many orders are asked for, so it suits the full rebuild. `sql/04_model.sql` takes that approach, with `row_number()`.

## 2. One week of orders

| Version | Time | What PostgreSQL did |
|---|---|---|
| `to_char(purchase_date, 'IYYY-IW') = '2018-10'` | 28 ms | Read all 99,000 orders |
| Same query, index on `purchase_date` | 28 ms | Read all orders again. The function hides the column from the index |
| `purchase_date >= '2018-03-05' AND purchase_date < '2018-03-12'`, with the index | 2 ms | Read only that week |

An index alone changed nothing. The filter had to be written on the bare column first.

These indexes are not part of the model. At this size the reports run quickly without them, and each index slows the load.
