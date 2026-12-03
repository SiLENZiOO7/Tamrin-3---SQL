-- database: retail_case.db

-- Question 1: Supplier sales in September and October 2026
-- Revenue uses the historical price version referenced by each order item.

SELECT
    s.supplier_name,

    COALESCE(SUM(
        CASE
            WHEN o.order_date >= '2026-09-01'
             AND o.order_date <  '2026-10-01'
            THEN oi.quantity
            ELSE 0
        END
    ), 0) AS september_units,

    ROUND(COALESCE(SUM(
        CASE
            WHEN o.order_date >= '2026-09-01'
             AND o.order_date <  '2026-10-01'
            THEN oi.quantity * ph.unit_price
            ELSE 0
        END
    ), 0), 2) AS september_sales,

    COALESCE(SUM(
        CASE
            WHEN o.order_date >= '2026-10-01'
             AND o.order_date <  '2026-11-01'
            THEN oi.quantity
            ELSE 0
        END
    ), 0) AS october_units,

    ROUND(COALESCE(SUM(
        CASE
            WHEN o.order_date >= '2026-10-01'
             AND o.order_date <  '2026-11-01'
            THEN oi.quantity * ph.unit_price
            ELSE 0
        END
    ), 0), 2) AS october_sales,

    CASE
        WHEN COALESCE(SUM(
            CASE
                WHEN o.order_date >= '2026-09-01'
                 AND o.order_date <  '2026-10-01'
                THEN oi.quantity * ph.unit_price
                ELSE 0
            END
        ), 0) = 0
        THEN NULL
        ELSE ROUND(
            100.0 * (
                SUM(
                    CASE
                        WHEN o.order_date >= '2026-10-01'
                         AND o.order_date <  '2026-11-01'
                        THEN oi.quantity * ph.unit_price
                        ELSE 0
                    END
                )
                -
                SUM(
                    CASE
                        WHEN o.order_date >= '2026-09-01'
                         AND o.order_date <  '2026-10-01'
                        THEN oi.quantity * ph.unit_price
                        ELSE 0
                    END
                )
            )
            /
            SUM(
                CASE
                    WHEN o.order_date >= '2026-09-01'
                     AND o.order_date <  '2026-10-01'
                    THEN oi.quantity * ph.unit_price
                    ELSE 0
                END
            ),
            2
        )
    END AS sales_change_percent

FROM suppliers AS s
LEFT JOIN products AS p
    ON p.supplier_id = s.supplier_id
LEFT JOIN order_items AS oi
    ON oi.product_id = p.product_id
LEFT JOIN orders AS o
    ON o.order_id = oi.order_id
   AND o.order_date >= '2026-09-01'
   AND o.order_date <  '2026-11-01'
LEFT JOIN price_history AS ph
    ON ph.price_id = oi.price_id

GROUP BY
    s.supplier_id,
    s.supplier_name

ORDER BY
    october_sales DESC,
    s.supplier_name;

-- Question 2-A: Count price increase, decrease and unchanged events

WITH price_events AS (
    SELECT
        new_price.product_id,
        CASE
            WHEN new_price.unit_price > old_price.unit_price
                THEN 'Increase'
            WHEN new_price.unit_price < old_price.unit_price
                THEN 'Decrease'
            ELSE 'No change'
        END AS event_type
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
)

SELECT
    event_type,
    COUNT(*) AS event_count,
    COUNT(DISTINCT product_id) AS distinct_products
FROM price_events
GROUP BY
    event_type
ORDER BY
    CASE event_type
        WHEN 'Increase' THEN 1
        WHEN 'Decrease' THEN 2
        WHEN 'No change' THEN 3
    END;

-- Question 2-B: Top 10 price increases by percentage

SELECT
    p.product_id,
    p.product_name,
    new_price.valid_from AS price_change_date,
    old_price.unit_price AS old_price,
    new_price.unit_price AS new_price,
    ROUND(
        100.0 * (new_price.unit_price - old_price.unit_price)
        / old_price.unit_price,
        2
    ) AS increase_percent,
    p.category,
    s.supplier_name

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

JOIN products AS p
    ON new_price.product_id = p.product_id

JOIN suppliers AS s
    ON p.supplier_id = s.supplier_id

WHERE
    new_price.valid_from >= '2026-09-01'
    AND new_price.valid_from < '2026-11-01'
    AND new_price.unit_price > old_price.unit_price

ORDER BY
    increase_percent DESC,
    new_price.valid_from,
    p.product_id

LIMIT 10;

-- Question 3-A: Net price changes between August and October

WITH boundary_prices AS (
    SELECT
        p.product_id,
        p.product_name,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE
                ph.product_id = p.product_id
                AND ph.valid_from <= '2026-08-31'
            ORDER BY
                ph.valid_from DESC
            LIMIT 1
        ) AS august_price,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE
                ph.product_id = p.product_id
                AND ph.valid_from <= '2026-10-31'
            ORDER BY
                ph.valid_from DESC
            LIMIT 1
        ) AS october_price

    FROM products AS p
)

SELECT
    product_id,
    product_name,
    august_price,
    october_price,

    ROUND(
        100.0 * (october_price - august_price)
        / august_price,
        2
    ) AS net_change_percent,

    CASE
        WHEN october_price > august_price THEN 'Increase'
        WHEN october_price < august_price THEN 'Decrease'
        ELSE 'No change'
    END AS net_change_type

FROM boundary_prices

ORDER BY
    product_id;

-- Question 3-B: Count net price changes

WITH boundary_prices AS (
    SELECT
        p.product_id,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE
                ph.product_id = p.product_id
                AND ph.valid_from <= '2026-08-31'
            ORDER BY ph.valid_from DESC
            LIMIT 1
        ) AS august_price,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE
                ph.product_id = p.product_id
                AND ph.valid_from <= '2026-10-31'
            ORDER BY ph.valid_from DESC
            LIMIT 1
        ) AS october_price

    FROM products AS p
)

SELECT
    CASE
        WHEN october_price > august_price THEN 'Increase'
        WHEN october_price < august_price THEN 'Decrease'
        ELSE 'No change'
    END AS net_change_type,

    COUNT(*) AS product_count

FROM boundary_prices

GROUP BY
    net_change_type

ORDER BY
    net_change_type;

-- Question 3-C: Top 5 products with highest net price increase

WITH boundary_prices AS (
    SELECT
        p.product_id,
        p.product_name,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE
                ph.product_id = p.product_id
                AND ph.valid_from <= '2026-08-31'
            ORDER BY ph.valid_from DESC
            LIMIT 1
        ) AS august_price,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE
                ph.product_id = p.product_id
                AND ph.valid_from <= '2026-10-31'
            ORDER BY ph.valid_from DESC
            LIMIT 1
        ) AS october_price

    FROM products AS p
)

SELECT
    product_id,
    product_name,
    august_price,
    october_price,

    ROUND(
        100.0 * (october_price - august_price)
        / august_price,
        2
    ) AS net_change_percent

FROM boundary_prices

WHERE
    august_price IS NOT NULL
    AND october_price IS NOT NULL
    AND october_price > august_price

ORDER BY
    net_change_percent DESC,
    product_id

LIMIT 5;

-- Question 3-D: Temporary price increases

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

boundary_prices AS (
    SELECT
        p.product_id,
        p.product_name,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE
                ph.product_id = p.product_id
                AND ph.valid_from <= '2026-08-31'
            ORDER BY ph.valid_from DESC
            LIMIT 1
        ) AS august_price,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE
                ph.product_id = p.product_id
                AND ph.valid_from <= '2026-10-31'
            ORDER BY ph.valid_from DESC
            LIMIT 1
        ) AS october_price

    FROM products AS p
)

SELECT
    bp.product_id,
    bp.product_name,
    bp.august_price,
    bp.october_price

FROM boundary_prices AS bp

JOIN increased_products AS ip
    ON bp.product_id = ip.product_id

WHERE
    bp.october_price <= bp.august_price

ORDER BY
    bp.product_id;

-- Question 4-A: Top 15 products by August 2026 units sold
-- An increase means a new price version is greater than the nearest prior version.

WITH price_increases AS (
    SELECT DISTINCT
        new_price.product_id
    FROM price_history AS new_price
    JOIN price_history AS old_price
        ON old_price.product_id = new_price.product_id
       AND old_price.valid_from = (
            SELECT MAX(previous_price.valid_from)
            FROM price_history AS previous_price
            WHERE previous_price.product_id = new_price.product_id
              AND previous_price.valid_from < new_price.valid_from
       )
    WHERE new_price.valid_from >= '2026-09-01'
      AND new_price.valid_from <  '2026-11-01'
      AND new_price.unit_price > old_price.unit_price
),

august_sales AS (
    SELECT
        oi.product_id,
        SUM(oi.quantity) AS august_units
    FROM order_items AS oi
    JOIN orders AS o
        ON o.order_id = oi.order_id
    WHERE o.order_date >= '2026-08-01'
      AND o.order_date <  '2026-09-01'
    GROUP BY oi.product_id
),

top_15 AS (
    SELECT
        p.product_id,
        p.product_name,
        p.category,
        s.supplier_name,
        a.august_units
    FROM august_sales AS a
    JOIN products AS p
        ON p.product_id = a.product_id
    JOIN suppliers AS s
        ON s.supplier_id = p.supplier_id
    ORDER BY a.august_units DESC, p.product_id
    LIMIT 15
)

SELECT
    t.product_id,
    t.product_name,
    t.category,
    t.supplier_name,
    t.august_units,
    CASE
        WHEN pi.product_id IS NOT NULL THEN 'Yes'
        ELSE 'No'
    END AS had_price_increase_in_september_or_october
FROM top_15 AS t
LEFT JOIN price_increases AS pi
    ON pi.product_id = t.product_id
ORDER BY
    t.august_units DESC,
    t.product_id;

-- Question 4-B: Summary indicators for the same top 15 products

WITH price_increases AS (
    SELECT DISTINCT
        new_price.product_id
    FROM price_history AS new_price
    JOIN price_history AS old_price
        ON old_price.product_id = new_price.product_id
       AND old_price.valid_from = (
            SELECT MAX(previous_price.valid_from)
            FROM price_history AS previous_price
            WHERE previous_price.product_id = new_price.product_id
              AND previous_price.valid_from < new_price.valid_from
       )
    WHERE new_price.valid_from >= '2026-09-01'
      AND new_price.valid_from <  '2026-11-01'
      AND new_price.unit_price > old_price.unit_price
),

august_sales AS (
    SELECT
        oi.product_id,
        SUM(oi.quantity) AS august_units
    FROM order_items AS oi
    JOIN orders AS o
        ON o.order_id = oi.order_id
    WHERE o.order_date >= '2026-08-01'
      AND o.order_date <  '2026-09-01'
    GROUP BY oi.product_id
),

top_15 AS (
    SELECT
        a.product_id,
        a.august_units
    FROM august_sales AS a
    ORDER BY a.august_units DESC, a.product_id
    LIMIT 15
),

top_15_flags AS (
    SELECT
        t.product_id,
        t.august_units,
        CASE
            WHEN pi.product_id IS NOT NULL THEN 1
            ELSE 0
        END AS has_increase
    FROM top_15 AS t
    LEFT JOIN price_increases AS pi
        ON pi.product_id = t.product_id
)

SELECT
    COUNT(*) AS top_15_product_count,
    SUM(has_increase) AS products_with_increase,
    ROUND(100.0 * SUM(has_increase) / COUNT(*), 2)
        AS percent_of_top_15_with_increase,
    SUM(august_units) AS total_august_units_of_top_15,
    SUM(CASE WHEN has_increase = 1 THEN august_units ELSE 0 END)
        AS august_units_of_products_with_increase,
    ROUND(
        100.0 * SUM(CASE WHEN has_increase = 1 THEN august_units ELSE 0 END)
        / SUM(august_units),
        2
    ) AS percent_of_top_15_august_units_from_products_with_increase
FROM top_15_flags;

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

-- Question 7: Sales change by store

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

store_sales AS (
    SELECT
        o.store_id,

        SUM(
            CASE
                WHEN o.order_date >= '2026-08-01'
                 AND o.order_date < '2026-09-01'
                THEN oi.quantity
                ELSE 0
            END
        ) AS august_units,

        SUM(
            CASE
                WHEN o.order_date >= '2026-10-01'
                 AND o.order_date < '2026-11-01'
                THEN oi.quantity
                ELSE 0
            END
        ) AS october_units

    FROM orders AS o
    JOIN order_items AS oi
        ON o.order_id = oi.order_id
    JOIN selected_products AS sp
        ON oi.product_id = sp.product_id

    WHERE
        (
            o.order_date >= '2026-08-01'
            AND o.order_date < '2026-09-01'
        )
        OR
        (
            o.order_date >= '2026-10-01'
            AND o.order_date < '2026-11-01'
        )

    GROUP BY
        o.store_id
),

store_comparison AS (
    SELECT
        store_id,
        august_units,
        october_units,

        CASE
            WHEN august_units = 0 THEN NULL
            ELSE ROUND(
                (
                    october_units * 100.0 / august_units
                ) - 100,
                2
            )
        END AS units_change_percent

    FROM store_sales
)

SELECT *
FROM store_comparison

ORDER BY
    CASE
        WHEN units_change_percent IS NULL THEN 1
        ELSE 0
    END,
    units_change_percent ASC;