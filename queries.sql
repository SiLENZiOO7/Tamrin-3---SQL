-- database: retail_case.db
-- Question 5-A: Compare sales in August and October
WITH selected_products AS (
    SELECT DISTINCT
        new_price.product_id
    FROM price_history AS new_price
    JOIN price_history AS old_price
        ON new_price.product_id = old_price.product_id
        AND old_price.valid_from = (
            SELECT MAX(previous_price.valid_from)
            FROM price_history AS previous_price
            WHERE
                previous_price.product_id = new_price.product_id
                AND previous_price.valid_from < new_price.valid_from
        )
    WHERE
        new_price.valid_from >= '2026-09-01'
        AND new_price.valid_from < '2026-10-01'
        AND new_price.unit_price > old_price.unit_price
),

august_sales AS (
    SELECT
        oi.product_id,
        SUM(oi.quantity) AS august_units,
        SUM(oi.quantity * ph.unit_price) AS august_revenue
    FROM order_items AS oi
    JOIN orders AS o
        ON oi.order_id = o.order_id
    JOIN price_history AS ph
        ON oi.price_id = ph.price_id
    WHERE
        o.order_date >= '2026-08-01'
        AND o.order_date < '2026-09-01'
    GROUP BY
        oi.product_id
),

october_sales AS (
    SELECT
        oi.product_id,
        SUM(oi.quantity) AS october_units,
        SUM(oi.quantity * ph.unit_price) AS october_revenue
    FROM order_items AS oi
    JOIN orders AS o
        ON oi.order_id = o.order_id
    JOIN price_history AS ph
        ON oi.price_id = ph.price_id
    WHERE
        o.order_date >= '2026-10-01'
        AND o.order_date < '2026-11-01'
    GROUP BY
        oi.product_id
)

SELECT
    sp.product_id,
    COALESCE(a.august_units, 0) AS august_units,
    COALESCE(a.august_revenue, 0) AS august_revenue,
    COALESCE(oct_sales.october_units, 0) AS october_units,
    COALESCE(oct_sales.october_revenue, 0) AS october_revenue,
    CASE
        WHEN COALESCE(a.august_units, 0) = 0 THEN NULL
        ELSE ROUND(
            (
                COALESCE(oct_sales.october_units, 0) * 100.0
                / a.august_units
            ) - 100,
            2
        )
    END AS units_change_percent
FROM selected_products AS sp
LEFT JOIN august_sales AS a
    ON sp.product_id = a.product_id
LEFT JOIN october_sales AS oct_sales
    ON sp.product_id = oct_sales.product_id
ORDER BY
    units_change_percent ASC;
-- Question 5-A: Top 5 products with largest sales decline

WITH selected_products AS (
    SELECT DISTINCT
        new_price.product_id
    FROM price_history AS new_price
    JOIN price_history AS old_price
        ON new_price.product_id = old_price.product_id
        AND old_price.valid_from = (
            SELECT MAX(previous_price.valid_from)
            FROM price_history AS previous_price
            WHERE
                previous_price.product_id = new_price.product_id
                AND previous_price.valid_from < new_price.valid_from
        )
    WHERE
        new_price.valid_from >= '2026-09-01'
        AND new_price.valid_from < '2026-10-01'
        AND new_price.unit_price > old_price.unit_price
),

august_sales AS (
    SELECT
        oi.product_id,
        SUM(oi.quantity) AS august_units
    FROM order_items AS oi
    JOIN orders AS o
        ON oi.order_id = o.order_id
    WHERE
        o.order_date >= '2026-08-01'
        AND o.order_date < '2026-09-01'
    GROUP BY
        oi.product_id
),

october_sales AS (
    SELECT
        oi.product_id,
        SUM(oi.quantity) AS october_units
    FROM order_items AS oi
    JOIN orders AS o
        ON oi.order_id = o.order_id
    WHERE
        o.order_date >= '2026-10-01'
        AND o.order_date < '2026-11-01'
    GROUP BY
        oi.product_id
),

sales_comparison AS (
    SELECT
        sp.product_id,
        COALESCE(a.august_units, 0) AS august_units,
        COALESCE(oct_sales.october_units, 0) AS october_units,
        ROUND(
            (
                COALESCE(oct_sales.october_units, 0) * 100.0
                / a.august_units
            ) - 100,
            2
        ) AS units_change_percent
    FROM selected_products AS sp
    LEFT JOIN august_sales AS a
        ON sp.product_id = a.product_id
    LEFT JOIN october_sales AS oct_sales
        ON sp.product_id = oct_sales.product_id
    WHERE
        COALESCE(a.august_units, 0) > 0
)

SELECT *
FROM sales_comparison
ORDER BY
    units_change_percent ASC
LIMIT 5;
-- Question 5-B: Decreased units but increased revenue

WITH selected_products AS (
    SELECT DISTINCT
        new_price.product_id
    FROM price_history AS new_price
    JOIN price_history AS old_price
        ON new_price.product_id = old_price.product_id
        AND old_price.valid_from = (
            SELECT MAX(previous_price.valid_from)
            FROM price_history AS previous_price
            WHERE
                previous_price.product_id = new_price.product_id
                AND previous_price.valid_from < new_price.valid_from
        )
    WHERE
        new_price.valid_from >= '2026-09-01'
        AND new_price.valid_from < '2026-10-01'
        AND new_price.unit_price > old_price.unit_price
),

august_sales AS (
    SELECT
        oi.product_id,
        SUM(oi.quantity) AS august_units,
        SUM(oi.quantity * ph.unit_price) AS august_revenue
    FROM order_items AS oi
    JOIN orders AS o
        ON oi.order_id = o.order_id
    JOIN price_history AS ph
        ON oi.price_id = ph.price_id
    WHERE
        o.order_date >= '2026-08-01'
        AND o.order_date < '2026-09-01'
    GROUP BY
        oi.product_id
),

october_sales AS (
    SELECT
        oi.product_id,
        SUM(oi.quantity) AS october_units,
        SUM(oi.quantity * ph.unit_price) AS october_revenue
    FROM order_items AS oi
    JOIN orders AS o
        ON oi.order_id = o.order_id
    JOIN price_history AS ph
        ON oi.price_id = ph.price_id
    WHERE
        o.order_date >= '2026-10-01'
        AND o.order_date < '2026-11-01'
    GROUP BY
        oi.product_id
),

sales_comparison AS (
    SELECT
        sp.product_id,
        COALESCE(a.august_units, 0) AS august_units,
        COALESCE(a.august_revenue, 0) AS august_revenue,
        COALESCE(oct_sales.october_units, 0) AS october_units,
        COALESCE(oct_sales.october_revenue, 0) AS october_revenue
    FROM selected_products AS sp
    LEFT JOIN august_sales AS a
        ON sp.product_id = a.product_id
    LEFT JOIN october_sales AS oct_sales
        ON sp.product_id = oct_sales.product_id
)

SELECT *
FROM sales_comparison
WHERE
    october_units < august_units
    AND october_revenue > august_revenue;