-- Raw layer: one table per source file, loaded without changes.
-- No primary/foreign keys here on purpose: 03_quality_checks.sql tests them first.
DROP SCHEMA IF EXISTS mart CASCADE;
DROP SCHEMA IF EXISTS raw CASCADE;
CREATE SCHEMA raw;
CREATE SCHEMA mart;

CREATE TABLE raw.orders (
    order_id                      text,
    customer_id                   text,
    order_status                  text,
    order_purchase_timestamp      timestamp,
    order_approved_at             timestamp,
    order_delivered_carrier_date  timestamp,
    order_delivered_customer_date timestamp,
    order_estimated_delivery_date timestamp
);

CREATE TABLE raw.order_items (
    order_id            text,
    order_item_id       int,
    product_id          text,
    seller_id           text,
    shipping_limit_date timestamp,
    price               numeric(12,2),
    freight_value       numeric(12,2)
);

CREATE TABLE raw.order_payments (
    order_id             text,
    payment_sequential   int,
    payment_type         text,
    payment_installments int,
    payment_value        numeric(12,2)
);

CREATE TABLE raw.order_reviews (
    review_id               text,
    order_id                text,
    review_score            int,
    review_comment_title    text,
    review_comment_message  text,
    review_creation_date    timestamp,
    review_answer_timestamp timestamp
);

CREATE TABLE raw.customers (
    customer_id              text,
    customer_unique_id       text,
    customer_zip_code_prefix text,
    customer_city            text,
    customer_state           text
);

CREATE TABLE raw.sellers (
    seller_id              text,
    seller_zip_code_prefix text,
    seller_city            text,
    seller_state           text
);

CREATE TABLE raw.products (
    product_id                 text,
    product_category_name      text,
    product_name_lenght        int,   -- misspelled in the source file
    product_description_lenght int,
    product_photos_qty         int,
    product_weight_g           int,
    product_length_cm          int,
    product_height_cm          int,
    product_width_cm           int
);

CREATE TABLE raw.category_translation (
    product_category_name         text,
    product_category_name_english text
);
