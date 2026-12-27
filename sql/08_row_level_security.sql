-- Row-level security: a regional user sees only their own customer states, in every table and
-- report view. Needs PostgreSQL 15+ (security_invoker views) and a user who can create roles.
-- The table owner is not restricted, so report.py still sees everything.
DO $$
DECLARE r text;
BEGIN
    FOREACH r IN ARRAY ARRAY['olist_south_manager', 'olist_rj_analyst'] LOOP
        IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = r) THEN
            EXECUTE format('CREATE ROLE %I NOLOGIN', r);
        END IF;
    END LOOP;
END $$;

CREATE TABLE mart.user_state (
    user_name      text,
    customer_state text,
    PRIMARY KEY (user_name, customer_state)
);
INSERT INTO mart.user_state VALUES
    ('olist_rj_analyst', 'RJ'),
    ('olist_south_manager', 'PR'), ('olist_south_manager', 'SC'), ('olist_south_manager', 'RS');

GRANT USAGE ON SCHEMA mart TO olist_south_manager, olist_rj_analyst;
GRANT SELECT ON ALL TABLES IN SCHEMA mart TO olist_south_manager, olist_rj_analyst;

ALTER TABLE mart.user_state       ENABLE ROW LEVEL SECURITY;
ALTER TABLE mart.dim_customer     ENABLE ROW LEVEL SECURITY;
ALTER TABLE mart.fact_orders      ENABLE ROW LEVEL SECURITY;
ALTER TABLE mart.fact_order_items ENABLE ROW LEVEL SECURITY;

-- Only dim_customer knows the state. The two fact tables inherit its filter through their keys.
CREATE POLICY own_rows ON mart.user_state FOR SELECT USING (user_name = current_user);
CREATE POLICY own_states ON mart.dim_customer FOR SELECT
    USING (customer_state IN (SELECT customer_state FROM mart.user_state));
CREATE POLICY own_states ON mart.fact_orders FOR SELECT
    USING (customer_id IN (SELECT customer_id FROM mart.dim_customer));
CREATE POLICY own_states ON mart.fact_order_items FOR SELECT
    USING (order_id IN (SELECT order_id FROM mart.fact_orders));

-- A view runs with its owner's rights by default, which would skip the policies.
ALTER VIEW mart.rpt_monthly         SET (security_invoker = true);
ALTER VIEW mart.rpt_state           SET (security_invoker = true);
ALTER VIEW mart.rpt_review_by_delay SET (security_invoker = true);
ALTER VIEW mart.rpt_seller_late     SET (security_invoker = true);
ALTER VIEW mart.rpt_dashboard       SET (security_invoker = true);

-- Test each role: same rows as filtering by hand, and nothing from another state.
DO $$
DECLARE
    r text; allowed text[]; orders_expected bigint; items_expected bigint; orders_seen bigint;
    items_seen bigint; states_seen text[];
BEGIN
    FOR r, allowed IN SELECT user_name, array_agg(customer_state ORDER BY customer_state)
                      FROM mart.user_state GROUP BY 1 LOOP
        SELECT count(DISTINCT f.order_id), count(i.order_id) INTO orders_expected, items_expected
        FROM mart.fact_orders f
        JOIN mart.dim_customer c USING (customer_id)
        LEFT JOIN mart.fact_order_items i USING (order_id)
        WHERE c.customer_state = ANY (allowed);

        EXECUTE format('SET LOCAL ROLE %I', r);
        SELECT count(*) INTO orders_seen FROM mart.fact_orders;
        SELECT count(*) INTO items_seen FROM mart.fact_order_items;
        SELECT array_agg(customer_state ORDER BY customer_state) INTO states_seen FROM mart.rpt_state;
        RESET ROLE;

        ASSERT orders_seen = orders_expected AND items_seen = items_expected AND states_seen = allowed,
               format('row-level security is wrong for %s', r);
        RAISE NOTICE '% sees % orders, states %', r, orders_seen, states_seen;
    END LOOP;
END $$;
