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
    
-- Question 6: Supplier and Category Analysis

WITH increased_products AS (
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
        AND new_price.valid_from < '2026-11-01'
        AND new_price.unit_price > old_price.unit_price
),

august_sales AS (
    SELECT
        oi.product_id,
        SUM(
            oi.quantity * ph.unit_price
        ) AS august_revenue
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

product_metrics AS (
    SELECT
        p.product_id,
        p.supplier_id,
        p.category,
        CASE
            WHEN ip.product_id IS NOT NULL THEN 1
            ELSE 0
        END AS has_increase,
        COALESCE(a.august_revenue, 0) AS august_revenue
    FROM products AS p
    LEFT JOIN increased_products AS ip
        ON p.product_id = ip.product_id
    LEFT JOIN august_sales AS a
        ON p.product_id = a.product_id
),

supplier_report AS (
    SELECT
        'Supplier' AS report_type,
        s.supplier_name AS group_name,
        COUNT(pm.product_id) AS total_products,
        SUM(pm.has_increase) AS increased_products,
        ROUND(
            100.0 * SUM(pm.has_increase)
            / COUNT(pm.product_id),
            2
        ) AS increased_percent,
        SUM(pm.august_revenue) AS august_revenue,
        CASE
            WHEN SUM(pm.august_revenue) = 0 THEN NULL
            ELSE ROUND(
                100.0 * SUM(
                    CASE
                        WHEN pm.has_increase = 1
                        THEN pm.august_revenue
                        ELSE 0
                    END
                ) / SUM(pm.august_revenue),
                2
            )
        END AS increased_revenue_share
    FROM product_metrics AS pm
    JOIN suppliers AS s
        ON pm.supplier_id = s.supplier_id
    GROUP BY
        s.supplier_id,
        s.supplier_name
),

category_report AS (
    SELECT
        'Category' AS report_type,
        pm.category AS group_name,
        COUNT(pm.product_id) AS total_products,
        SUM(pm.has_increase) AS increased_products,
        ROUND(
            100.0 * SUM(pm.has_increase)
            / COUNT(pm.product_id),
            2
        ) AS increased_percent,
        SUM(pm.august_revenue) AS august_revenue,
        CASE
            WHEN SUM(pm.august_revenue) = 0 THEN NULL
            ELSE ROUND(
                100.0 * SUM(
                    CASE
                        WHEN pm.has_increase = 1
                        THEN pm.august_revenue
                        ELSE 0
                    END
                ) / SUM(pm.august_revenue),
                2
            )
        END AS increased_revenue_share
    FROM product_metrics AS pm
    GROUP BY
        pm.category
)

SELECT *
FROM supplier_report

UNION ALL

SELECT *
FROM category_report

ORDER BY
    report_type,
    group_name;