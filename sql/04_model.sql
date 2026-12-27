-- Star schema for reporting. Reporting window: orders purchased Jan 2017 - Aug 2018
-- (earlier and later months hold only a handful of orders).

CREATE TABLE mart.dim_customer AS
SELECT customer_id, customer_unique_id, initcap(customer_city) AS customer_city, customer_state
FROM raw.customers;
ALTER TABLE mart.dim_customer ADD PRIMARY KEY (customer_id);

CREATE TABLE mart.dim_seller AS
SELECT seller_id, initcap(seller_city) AS seller_city, seller_state
FROM raw.sellers;
ALTER TABLE mart.dim_seller ADD PRIMARY KEY (seller_id);

CREATE TABLE mart.dim_product AS
SELECT p.product_id,
       replace(coalesce(t.product_category_name_english, p.product_category_name, 'unknown'), '_', ' ') AS category,
       p.product_weight_g
FROM raw.products p
LEFT JOIN raw.category_translation t USING (product_category_name);
ALTER TABLE mart.dim_product ADD PRIMARY KEY (product_id);

CREATE TABLE mart.dim_date AS
SELECT d::date AS date_key,
       extract(year FROM d)::int AS year,
       extract(quarter FROM d)::int AS quarter,
       extract(month FROM d)::int AS month_no,
       to_char(d, 'Mon YYYY') AS month_label,
       date_trunc('month', d)::date AS month_start,
       extract(isodow FROM d)::int AS weekday_no
FROM generate_series('2017-01-01'::date, '2018-08-31'::date, interval '1 day') d;
ALTER TABLE mart.dim_date ADD PRIMARY KEY (date_key);

-- One row per order ----------------------------------------------------------
CREATE TABLE mart.fact_orders AS
WITH latest_review AS (
    SELECT order_id, review_score
    FROM (
        SELECT order_id, review_score,
               row_number() OVER (PARTITION BY order_id
                                  ORDER BY review_answer_timestamp DESC, review_id) AS rn
        FROM raw.order_reviews
    ) r
    WHERE rn = 1
),
items AS (
    SELECT order_id,
           count(*)                  AS item_count,
           count(DISTINCT seller_id) AS seller_count,
           sum(price)                AS sales_value,
           sum(freight_value)        AS freight_value,
           max(shipping_limit_date)  AS ship_by
    FROM raw.order_items
    GROUP BY order_id
),
base AS (
    SELECT o.order_id, o.customer_id, o.order_status,
           o.order_purchase_timestamp::date      AS purchase_date,
           o.order_estimated_delivery_date::date AS promised_date,
           o.order_delivered_customer_date::date AS delivered_date,
           coalesce(i.item_count, 0)    AS item_count,
           coalesce(i.seller_count, 0)  AS seller_count,
           coalesce(i.sales_value, 0)   AS sales_value,
           coalesce(i.freight_value, 0) AS freight_value,
           r.review_score,
           (o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL) AS is_sla_order,
           o.order_delivered_carrier_date > i.ship_by AS seller_handover_late,
           o.order_purchase_timestamp, o.order_approved_at,
           o.order_delivered_carrier_date, o.order_delivered_customer_date
    FROM raw.orders o
    LEFT JOIN items i USING (order_id)
    LEFT JOIN latest_review r USING (order_id)
    WHERE o.order_purchase_timestamp >= '2017-01-01'
      AND o.order_purchase_timestamp <  '2018-09-01'
)
SELECT order_id, customer_id, order_status, purchase_date, promised_date, delivered_date,
       item_count, seller_count, sales_value, freight_value, review_score, is_sla_order,
       CASE WHEN is_sla_order THEN delivered_date > promised_date END               AS is_late,
       CASE WHEN is_sla_order THEN greatest(delivered_date - promised_date, 0) END  AS days_late,
       CASE WHEN is_sla_order THEN delivered_date - purchase_date END               AS delivery_days,
       CASE WHEN is_sla_order THEN promised_date - purchase_date END                AS promised_days,
       CASE WHEN is_sla_order AND delivered_date > promised_date THEN
            CASE WHEN order_delivered_carrier_date IS NULL OR seller_handover_late IS NULL THEN 'Unknown'
                 WHEN seller_handover_late THEN 'Seller handed over late'
                 ELSE 'Late in transit' END
       END AS late_reason,
       -- Stage durations only where the three timestamps are in a valid order
       CASE WHEN is_sla_order AND order_approved_at <= order_delivered_carrier_date
             AND order_delivered_carrier_date <= order_delivered_customer_date
            THEN round((extract(epoch FROM order_delivered_carrier_date - order_purchase_timestamp) / 86400)::numeric, 2)
       END AS handling_days,
       CASE WHEN is_sla_order AND order_approved_at <= order_delivered_carrier_date
             AND order_delivered_carrier_date <= order_delivered_customer_date
            THEN round((extract(epoch FROM order_delivered_customer_date - order_delivered_carrier_date) / 86400)::numeric, 2)
       END AS transit_days
FROM base;
ALTER TABLE mart.fact_orders ADD PRIMARY KEY (order_id);
ALTER TABLE mart.fact_orders ADD FOREIGN KEY (customer_id) REFERENCES mart.dim_customer;
ALTER TABLE mart.fact_orders ADD FOREIGN KEY (purchase_date) REFERENCES mart.dim_date;

-- One row per order line -----------------------------------------------------
CREATE TABLE mart.fact_order_items AS
SELECT i.order_id, i.order_item_id, i.product_id, i.seller_id, i.price, i.freight_value
FROM raw.order_items i
JOIN mart.fact_orders f USING (order_id);
ALTER TABLE mart.fact_order_items ADD PRIMARY KEY (order_id, order_item_id);
ALTER TABLE mart.fact_order_items ADD FOREIGN KEY (order_id) REFERENCES mart.fact_orders;
ALTER TABLE mart.fact_order_items ADD FOREIGN KEY (product_id) REFERENCES mart.dim_product;
ALTER TABLE mart.fact_order_items ADD FOREIGN KEY (seller_id) REFERENCES mart.dim_seller;
ANALYZE;
