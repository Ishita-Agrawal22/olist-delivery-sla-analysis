-- One view per report table. report.py and any BI tool read these.
-- Base for every late rate: delivered orders with a delivery date (is_sla_order).

-- Monthly KPIs with month-on-month sales growth
CREATE OR REPLACE VIEW mart.rpt_monthly AS
WITH m AS (
    SELECT d.month_start,
           count(*)                                      AS orders,
           sum(f.sales_value)                            AS sales_value,
           count(*) FILTER (WHERE f.is_sla_order)        AS delivered_orders,
           count(*) FILTER (WHERE f.is_late)             AS late_orders,
           count(*) FILTER (WHERE f.late_reason = 'Late in transit')         AS late_transit,
           count(*) FILTER (WHERE f.late_reason = 'Seller handed over late') AS late_seller,
           round(avg(f.delivery_days), 1)                AS avg_delivery_days,
           round(avg(f.promised_days), 1)                AS avg_promised_days,
           round(avg(f.review_score), 2)                 AS avg_review
    FROM mart.fact_orders f
    JOIN mart.dim_date d ON d.date_key = f.purchase_date
    GROUP BY d.month_start
)
SELECT *,
       round(late_orders::numeric / delivered_orders, 4) AS late_rate,
       round(sales_value / lag(sales_value) OVER (ORDER BY month_start) - 1, 4) AS sales_growth_mom
FROM m
ORDER BY month_start;

-- Customer states: late rate next to each state's share of all late orders
CREATE OR REPLACE VIEW mart.rpt_state AS
SELECT c.customer_state,
       count(*)                                   AS delivered_orders,
       count(*) FILTER (WHERE f.is_late)          AS late_orders,
       round(avg(f.is_late::int), 4)              AS late_rate,
       round(count(*)::numeric / sum(count(*)) OVER (), 4) AS share_of_orders,
       round(count(*) FILTER (WHERE f.is_late)::numeric
             / sum(count(*) FILTER (WHERE f.is_late)) OVER (), 4) AS share_of_late,
       round(avg(f.handling_days), 1)             AS avg_handling_days,
       round(avg(f.transit_days), 1)              AS avg_transit_days,
       round(avg(f.promised_days), 1)             AS avg_promised_days,
       round(avg(f.review_score), 2)              AS avg_review
FROM mart.fact_orders f
JOIN mart.dim_customer c USING (customer_id)
WHERE f.is_sla_order
GROUP BY c.customer_state
ORDER BY late_orders DESC;

-- Review score by how late the order arrived
CREATE OR REPLACE VIEW mart.rpt_review_by_delay AS
SELECT CASE WHEN days_late = 0  THEN 'On time'
            WHEN days_late <= 3 THEN '1-3 days late'
            WHEN days_late <= 7 THEN '4-7 days late'
            ELSE '8+ days late' END                    AS delay_bucket,
       min(days_late)                                  AS sort_key,
       count(review_score)                             AS reviewed_orders,
       round(avg(review_score), 2)                     AS avg_review,
       round(avg((review_score <= 2)::int), 4)         AS low_score_share
FROM mart.fact_orders
WHERE is_sla_order
GROUP BY 1
ORDER BY 2;

-- Sellers ranked by late handovers, with running share (Pareto).
-- Single-seller orders only, so each late order belongs to exactly one seller.
CREATE OR REPLACE VIEW mart.rpt_seller_late AS
WITH s AS (
    SELECT i.seller_id,
           count(DISTINCT f.order_id) AS delivered_orders,
           count(DISTINCT f.order_id) FILTER (WHERE f.late_reason = 'Seller handed over late') AS late_handovers
    FROM mart.fact_order_items i
    JOIN mart.fact_orders f USING (order_id)
    WHERE f.is_sla_order AND f.seller_count = 1
    GROUP BY i.seller_id
)
SELECT row_number() OVER w AS seller_rank,
       s.seller_id, d.seller_city, d.seller_state, s.delivered_orders, s.late_handovers,
       round(s.late_handovers::numeric / s.delivered_orders, 4) AS late_handover_rate,
       round(sum(s.late_handovers) OVER w / sum(s.late_handovers) OVER (), 4) AS running_share
FROM s
JOIN mart.dim_seller d USING (seller_id)
WINDOW w AS (ORDER BY s.late_handovers DESC, s.seller_id)
ORDER BY seller_rank;

-- Month x state totals (sums only, so the dashboard can filter and re-aggregate)
CREATE OR REPLACE VIEW mart.rpt_dashboard AS
SELECT to_char(d.month_start, 'YYYY-MM') AS month,
       c.customer_state AS state,
       count(*) AS orders,
       round(sum(f.sales_value))::int AS sales,
       count(*) FILTER (WHERE f.is_sla_order) AS delivered,
       count(*) FILTER (WHERE f.is_late) AS late,
       count(*) FILTER (WHERE f.late_reason = 'Seller handed over late') AS late_seller,
       coalesce(sum(f.review_score) FILTER (WHERE f.is_sla_order AND NOT f.is_late), 0) AS ontime_score,
       count(f.review_score) FILTER (WHERE f.is_sla_order AND NOT f.is_late) AS ontime_reviews,
       coalesce(sum(f.review_score) FILTER (WHERE f.is_late), 0) AS late_score,
       count(f.review_score) FILTER (WHERE f.is_late) AS late_reviews
FROM mart.fact_orders f
JOIN mart.dim_date d ON d.date_key = f.purchase_date
JOIN mart.dim_customer c USING (customer_id)
GROUP BY 1, 2
ORDER BY 1, 2;
