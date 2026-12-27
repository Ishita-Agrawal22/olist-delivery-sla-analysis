-- SLA report for any period and state, without editing the SQL:
--   psql -d olist -v date_from=2018-01-01 -v date_to=2018-03-31 -v state=RJ -f sql/report_by_period.sql
-- Leave state out for all states. Both dates are included.
\if :{?state}
\else
    \set state ALL
\endif

SELECT to_char(f.purchase_date, 'YYYY-MM')                 AS month,
       count(*)                                            AS delivered_orders,
       count(*) FILTER (WHERE f.is_late)                   AS late_orders,
       round(100 * avg(f.is_late::int), 1)                 AS late_pct,
       round(avg(f.transit_days), 1)                       AS avg_transit_days,
       round(avg(f.review_score), 2)                       AS avg_review
FROM mart.fact_orders f
JOIN mart.dim_customer c USING (customer_id)
WHERE f.is_sla_order
  AND f.purchase_date BETWEEN :'date_from'::date AND :'date_to'::date
  AND (:'state' = 'ALL' OR c.customer_state = :'state')
GROUP BY 1
ORDER BY 1;
