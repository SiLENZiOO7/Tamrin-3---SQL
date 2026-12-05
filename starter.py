from pathlib import Path
import csv
import sqlite3

import pandas as pd
from tabulate import tabulate


DATA_DIR = Path(__file__).resolve().parent
DB_FILE = DATA_DIR / "retail_case.db"

SCHEMA = """
DROP TABLE IF EXISTS order_items;
DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS price_history;
DROP TABLE IF EXISTS products;
DROP TABLE IF EXISTS suppliers;

CREATE TABLE suppliers (
    supplier_id INTEGER PRIMARY KEY,
    supplier_name TEXT NOT NULL
);

CREATE TABLE products (
    product_id INTEGER PRIMARY KEY,
    product_name TEXT NOT NULL,
    category TEXT NOT NULL,
    supplier_id INTEGER NOT NULL REFERENCES suppliers(supplier_id)
);

CREATE TABLE price_history (
    price_id INTEGER PRIMARY KEY,
    product_id INTEGER NOT NULL REFERENCES products(product_id),
    valid_from TEXT NOT NULL,
    unit_price REAL NOT NULL CHECK (unit_price > 0),
    UNIQUE(product_id, valid_from)
);

CREATE TABLE orders (
    order_id INTEGER PRIMARY KEY,
    order_date TEXT NOT NULL,
    store_id INTEGER NOT NULL
);

CREATE TABLE order_items (
    order_item_id INTEGER PRIMARY KEY,
    order_id INTEGER NOT NULL REFERENCES orders(order_id),
    product_id INTEGER NOT NULL REFERENCES products(product_id),
    price_id INTEGER NOT NULL REFERENCES price_history(price_id),
    quantity INTEGER NOT NULL CHECK (quantity > 0)
);

CREATE INDEX idx_price_history ON price_history(product_id, valid_from);
CREATE INDEX idx_orders_date ON orders(order_date);
CREATE INDEX idx_items_product ON order_items(product_id);
CREATE INDEX idx_items_order ON order_items(order_id);
"""

TABLE_COLUMNS = {
    "suppliers": ["supplier_id", "supplier_name"],
    "products": ["product_id", "product_name", "category", "supplier_id"],
    "price_history": ["price_id", "product_id", "valid_from", "unit_price"],
    "orders": ["order_id", "order_date", "store_id"],
    "order_items": ["order_item_id", "order_id", "product_id", "price_id", "quantity"],
}


def connect_db(rebuild=True):
    con = sqlite3.connect(DB_FILE)
    con.row_factory = sqlite3.Row
    con.execute("PRAGMA foreign_keys = ON")

    if rebuild:
        con.executescript(SCHEMA)

        for table, columns in TABLE_COLUMNS.items():
            path = DATA_DIR / f"{table}.csv"

            with path.open("r", encoding="utf-8-sig", newline="") as file:
                reader = csv.DictReader(file)

                if reader.fieldnames != columns:
                    raise ValueError(f"Unexpected columns in {path.name}")

                names = ", ".join(columns)
                params = ", ".join("?" for _ in columns)
                statement = f"INSERT INTO {table} ({names}) VALUES ({params})"

                con.executemany(
                    statement,
                    ([row[column] for column in columns] for row in reader),
                )

        con.commit()

    return con


QUERIES = {
    "Q1": """\nWITH supplier_sales AS (
    SELECT
        s.supplier_id,
        s.supplier_name,

        SUM(
            CASE
                WHEN o.order_date >= '2026-09-01'
                 AND o.order_date < '2026-10-01'
                THEN oi.quantity
                ELSE 0
            END
        ) AS september_units,

        SUM(
            CASE
                WHEN o.order_date >= '2026-10-01'
                 AND o.order_date < '2026-11-01'
                THEN oi.quantity
                ELSE 0
            END
        ) AS october_units,

        SUM(
            CASE
                WHEN o.order_date >= '2026-09-01'
                 AND o.order_date < '2026-10-01'
                THEN oi.quantity * ph.unit_price
                ELSE 0
            END
        ) AS september_revenue,

        SUM(
            CASE
                WHEN o.order_date >= '2026-10-01'
                 AND o.order_date < '2026-11-01'
                THEN oi.quantity * ph.unit_price
                ELSE 0
            END
        ) AS october_revenue

    FROM suppliers AS s

    LEFT JOIN products AS p
        ON p.supplier_id = s.supplier_id

    LEFT JOIN order_items AS oi
        ON oi.product_id = p.product_id

    LEFT JOIN orders AS o
        ON o.order_id = oi.order_id
       AND o.order_date >= '2026-09-01'
       AND o.order_date < '2026-11-01'

    LEFT JOIN price_history AS ph
        ON ph.price_id = oi.price_id

    GROUP BY
        s.supplier_id,
        s.supplier_name
)

SELECT
    supplier_name,
    september_units,
    october_units,
    ROUND(september_revenue, 2) AS september_revenue,
    ROUND(october_revenue, 2) AS october_revenue,

    CASE
        WHEN september_revenue = 0 THEN NULL
        ELSE ROUND(
            100.0 * (october_revenue - september_revenue)
            / september_revenue,
            2
        )
    END AS revenue_change_percent

FROM supplier_sales

ORDER BY
    october_revenue DESC,
    supplier_name;\n    """,
    "Q2_A": """\nWITH price_events AS (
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
            WHERE previous_price.product_id = new_price.product_id
              AND previous_price.valid_from < new_price.valid_from
       )

    WHERE new_price.valid_from >= '2026-09-01'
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
        ELSE 3
    END;\n    """,
    "Q2_B": """\nSELECT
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
        WHERE previous_price.product_id = new_price.product_id
          AND previous_price.valid_from < new_price.valid_from
   )

JOIN products AS p
    ON new_price.product_id = p.product_id

JOIN suppliers AS s
    ON p.supplier_id = s.supplier_id

WHERE new_price.valid_from >= '2026-09-01'
  AND new_price.valid_from < '2026-11-01'
  AND new_price.unit_price > old_price.unit_price
  AND old_price.unit_price > 0

ORDER BY
    increase_percent DESC,
    new_price.valid_from,
    p.product_id

LIMIT 10;\n    """,
    "Q3_A": """\nWITH boundary_prices AS (
    SELECT
        p.product_id,
        p.product_name,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE ph.product_id = p.product_id
              AND ph.valid_from <= '2026-08-31'
            ORDER BY ph.valid_from DESC
            LIMIT 1
        ) AS august_price,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE ph.product_id = p.product_id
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

    CASE
        WHEN august_price IS NULL
          OR october_price IS NULL
          OR august_price = 0
        THEN NULL
        ELSE ROUND(
            100.0 * (october_price - august_price)
            / august_price,
            2
        )
    END AS net_change_percent,

    CASE
        WHEN august_price IS NULL
          OR october_price IS NULL
        THEN 'Insufficient data'
        WHEN october_price > august_price
        THEN 'Net increase'
        WHEN october_price < august_price
        THEN 'Net decrease'
        ELSE 'No net change'
    END AS net_change_type

FROM boundary_prices

ORDER BY
    product_id;\n    """,
    "Q3_B": """\nWITH boundary_prices AS (
    SELECT
        p.product_id,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE ph.product_id = p.product_id
              AND ph.valid_from <= '2026-08-31'
            ORDER BY ph.valid_from DESC
            LIMIT 1
        ) AS august_price,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE ph.product_id = p.product_id
              AND ph.valid_from <= '2026-10-31'
            ORDER BY ph.valid_from DESC
            LIMIT 1
        ) AS october_price

    FROM products AS p
),

classified_products AS (
    SELECT
        product_id,

        CASE
            WHEN august_price IS NULL
              OR october_price IS NULL
            THEN 'Insufficient data'
            WHEN october_price > august_price
            THEN 'Net increase'
            WHEN october_price < august_price
            THEN 'Net decrease'
            ELSE 'No net change'
        END AS net_change_type

    FROM boundary_prices
)

SELECT
    net_change_type,
    COUNT(*) AS product_count

FROM classified_products

GROUP BY
    net_change_type

ORDER BY
    net_change_type;\n    """,
    "Q3_C": """\nWITH boundary_prices AS (
    SELECT
        p.product_id,
        p.product_name,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE ph.product_id = p.product_id
              AND ph.valid_from <= '2026-08-31'
            ORDER BY ph.valid_from DESC
            LIMIT 1
        ) AS august_price,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE ph.product_id = p.product_id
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
    ) AS net_increase_percent

FROM boundary_prices

WHERE august_price IS NOT NULL
  AND october_price IS NOT NULL
  AND august_price > 0
  AND october_price > august_price

ORDER BY
    net_increase_percent DESC,
    product_id

LIMIT 5;\n    """,
    "Q3_D": """\nWITH increased_products AS (
    SELECT DISTINCT
        new_price.product_id

    FROM price_history AS new_price

    JOIN price_history AS old_price
        ON new_price.product_id = old_price.product_id
       AND old_price.valid_from = (
            SELECT MAX(previous_price.valid_from)
            FROM price_history AS previous_price
            WHERE previous_price.product_id = new_price.product_id
              AND previous_price.valid_from < new_price.valid_from
       )

    WHERE new_price.valid_from >= '2026-09-01'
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
            WHERE ph.product_id = p.product_id
              AND ph.valid_from <= '2026-08-31'
            ORDER BY ph.valid_from DESC
            LIMIT 1
        ) AS august_price,

        (
            SELECT ph.unit_price
            FROM price_history AS ph
            WHERE ph.product_id = p.product_id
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

WHERE bp.august_price IS NOT NULL
  AND bp.october_price IS NOT NULL
  AND bp.october_price <= bp.august_price

ORDER BY
    bp.product_id;\n    """,
    "Q4_A": """\nWITH price_increases AS (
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
      AND new_price.valid_from < '2026-11-01'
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
      AND o.order_date < '2026-09-01'

    GROUP BY
        oi.product_id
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

    ORDER BY
        a.august_units DESC,
        p.product_id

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
    END AS had_price_increase

FROM top_15 AS t

LEFT JOIN price_increases AS pi
    ON pi.product_id = t.product_id

ORDER BY
    t.august_units DESC,
    t.product_id;\n    """,
    "Q4_B": """\nWITH price_increases AS (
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
      AND new_price.valid_from < '2026-11-01'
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
      AND o.order_date < '2026-09-01'

    GROUP BY
        oi.product_id
),

top_15 AS (
    SELECT
        product_id,
        august_units

    FROM august_sales

    ORDER BY
        august_units DESC,
        product_id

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

    SUM(has_increase) AS increased_product_count,

    ROUND(
        100.0 * SUM(has_increase) / COUNT(*),
        2
    ) AS increased_product_percent,

    SUM(august_units) AS top_15_august_units,

    SUM(
        CASE
            WHEN has_increase = 1 THEN august_units
            ELSE 0
        END
    ) AS increased_products_august_units,

    CASE
        WHEN SUM(august_units) = 0 THEN NULL
        ELSE ROUND(
            100.0 * SUM(
                CASE
                    WHEN has_increase = 1 THEN august_units
                    ELSE 0
                END
            ) / SUM(august_units),
            2
        )
    END AS increased_products_share_of_august_units

FROM top_15_flags;\n    """,
    "Q5_A": """\nWITH selected_products AS (
    SELECT DISTINCT
        new_price.product_id

    FROM price_history AS new_price

    JOIN price_history AS old_price
        ON new_price.product_id = old_price.product_id
       AND old_price.valid_from = (
            SELECT MAX(previous_price.valid_from)
            FROM price_history AS previous_price
            WHERE previous_price.product_id = new_price.product_id
              AND previous_price.valid_from < new_price.valid_from
       )

    WHERE new_price.valid_from >= '2026-09-01'
      AND new_price.valid_from < '2026-10-01'
      AND new_price.unit_price > old_price.unit_price
),

monthly_sales AS (
    SELECT
        sp.product_id,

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
        ) AS october_units,

        SUM(
            CASE
                WHEN o.order_date >= '2026-08-01'
                 AND o.order_date < '2026-09-01'
                THEN oi.quantity * ph.unit_price
                ELSE 0
            END
        ) AS august_revenue,

        SUM(
            CASE
                WHEN o.order_date >= '2026-10-01'
                 AND o.order_date < '2026-11-01'
                THEN oi.quantity * ph.unit_price
                ELSE 0
            END
        ) AS october_revenue

    FROM selected_products AS sp

    LEFT JOIN order_items AS oi
        ON oi.product_id = sp.product_id

    LEFT JOIN orders AS o
        ON o.order_id = oi.order_id
       AND (
            (o.order_date >= '2026-08-01' AND o.order_date < '2026-09-01')
            OR
            (o.order_date >= '2026-10-01' AND o.order_date < '2026-11-01')
       )

    LEFT JOIN price_history AS ph
        ON ph.price_id = oi.price_id

    GROUP BY
        sp.product_id
)

SELECT
    p.product_id,
    p.product_name,
    ms.august_units,
    ms.october_units,
    ROUND(ms.august_revenue, 2) AS august_revenue,
    ROUND(ms.october_revenue, 2) AS october_revenue,

    CASE
        WHEN ms.august_units = 0 THEN NULL
        ELSE ROUND(
            100.0 * (ms.october_units - ms.august_units)
            / ms.august_units,
            2
        )
    END AS units_change_percent

FROM monthly_sales AS ms

JOIN products AS p
    ON p.product_id = ms.product_id

ORDER BY
    CASE
        WHEN ms.august_units = 0 THEN 1
        ELSE 0
    END,
    units_change_percent ASC,
    p.product_id;\n    """,
    "Q5_B": """\nWITH selected_products AS (
    SELECT DISTINCT
        new_price.product_id
    FROM price_history AS new_price
    JOIN price_history AS old_price
        ON new_price.product_id = old_price.product_id
       AND old_price.valid_from = (
            SELECT MAX(previous_price.valid_from)
            FROM price_history AS previous_price
            WHERE previous_price.product_id = new_price.product_id
              AND previous_price.valid_from < new_price.valid_from
       )
    WHERE new_price.valid_from >= '2026-09-01'
      AND new_price.valid_from < '2026-10-01'
      AND new_price.unit_price > old_price.unit_price
),

monthly_sales AS (
    SELECT
        sp.product_id,

        SUM(CASE
            WHEN o.order_date >= '2026-08-01'
             AND o.order_date < '2026-09-01'
            THEN oi.quantity
            ELSE 0
        END) AS august_units,

        SUM(CASE
            WHEN o.order_date >= '2026-10-01'
             AND o.order_date < '2026-11-01'
            THEN oi.quantity
            ELSE 0
        END) AS october_units,

        SUM(CASE
            WHEN o.order_date >= '2026-08-01'
             AND o.order_date < '2026-09-01'
            THEN oi.quantity * ph.unit_price
            ELSE 0
        END) AS august_revenue,

        SUM(CASE
            WHEN o.order_date >= '2026-10-01'
             AND o.order_date < '2026-11-01'
            THEN oi.quantity * ph.unit_price
            ELSE 0
        END) AS october_revenue

    FROM selected_products AS sp

    LEFT JOIN order_items AS oi
        ON oi.product_id = sp.product_id

    LEFT JOIN orders AS o
        ON o.order_id = oi.order_id
       AND (
            (o.order_date >= '2026-08-01' AND o.order_date < '2026-09-01')
            OR
            (o.order_date >= '2026-10-01' AND o.order_date < '2026-11-01')
       )

    LEFT JOIN price_history AS ph
        ON ph.price_id = oi.price_id

    GROUP BY
        sp.product_id
)

SELECT
    p.product_id,
    p.product_name,
    ms.august_units,
    ms.october_units,
    ROUND(ms.august_revenue, 2) AS august_revenue,
    ROUND(ms.october_revenue, 2) AS october_revenue,

    ROUND(
        100.0 * (ms.october_units - ms.august_units)
        / ms.august_units,
        2
    ) AS units_change_percent

FROM monthly_sales AS ms

JOIN products AS p
    ON p.product_id = ms.product_id

WHERE ms.august_units > 0
  AND ms.october_units < ms.august_units

ORDER BY
    units_change_percent ASC,
    p.product_id

LIMIT 5;\n    """,
    "Q5_C": """\nWITH selected_products AS (
    SELECT DISTINCT
        new_price.product_id

    FROM price_history AS new_price

    JOIN price_history AS old_price
        ON new_price.product_id = old_price.product_id
       AND old_price.valid_from = (
            SELECT MAX(previous_price.valid_from)
            FROM price_history AS previous_price
            WHERE previous_price.product_id = new_price.product_id
              AND previous_price.valid_from < new_price.valid_from
       )

    WHERE new_price.valid_from >= '2026-09-01'
      AND new_price.valid_from < '2026-10-01'
      AND new_price.unit_price > old_price.unit_price
),

monthly_sales AS (
    SELECT
        sp.product_id,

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
        ) AS october_units,

        SUM(
            CASE
                WHEN o.order_date >= '2026-08-01'
                 AND o.order_date < '2026-09-01'
                THEN oi.quantity * ph.unit_price
                ELSE 0
            END
        ) AS august_revenue,

        SUM(
            CASE
                WHEN o.order_date >= '2026-10-01'
                 AND o.order_date < '2026-11-01'
                THEN oi.quantity * ph.unit_price
                ELSE 0
            END
        ) AS october_revenue

    FROM selected_products AS sp

    LEFT JOIN order_items AS oi
        ON oi.product_id = sp.product_id

    LEFT JOIN orders AS o
        ON o.order_id = oi.order_id
       AND (
            (o.order_date >= '2026-08-01' AND o.order_date < '2026-09-01')
            OR
            (o.order_date >= '2026-10-01' AND o.order_date < '2026-11-01')
       )

    LEFT JOIN price_history AS ph
        ON ph.price_id = oi.price_id

    GROUP BY
        sp.product_id
)

SELECT
    p.product_id,
    p.product_name,
    ms.august_units,
    ms.october_units,
    ROUND(ms.august_revenue, 2) AS august_revenue,
    ROUND(ms.october_revenue, 2) AS october_revenue

FROM monthly_sales AS ms

JOIN products AS p
    ON p.product_id = ms.product_id

WHERE ms.october_units < ms.august_units
  AND ms.october_revenue > ms.august_revenue

ORDER BY
    p.product_id;\n    """,
    "Q6": """\nWITH increased_products AS (
    SELECT DISTINCT
        new_price.product_id

    FROM price_history AS new_price

    JOIN price_history AS old_price
        ON new_price.product_id = old_price.product_id
       AND old_price.valid_from = (
            SELECT MAX(previous_price.valid_from)
            FROM price_history AS previous_price
            WHERE previous_price.product_id = new_price.product_id
              AND previous_price.valid_from < new_price.valid_from
       )

    WHERE new_price.valid_from >= '2026-09-01'
      AND new_price.valid_from < '2026-11-01'
      AND new_price.unit_price > old_price.unit_price
),

august_sales AS (
    SELECT
        oi.product_id,
        SUM(oi.quantity * ph.unit_price) AS august_revenue

    FROM order_items AS oi

    JOIN orders AS o
        ON oi.order_id = o.order_id

    JOIN price_history AS ph
        ON oi.price_id = ph.price_id

    WHERE o.order_date >= '2026-08-01'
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

        SUM(
            CASE
                WHEN pm.has_increase = 1 THEN 1
                ELSE 0
            END
        ) AS increased_products,

        CASE
            WHEN COUNT(pm.product_id) = 0 THEN NULL
            ELSE ROUND(
                100.0 * SUM(
                    CASE
                        WHEN pm.has_increase = 1 THEN 1
                        ELSE 0
                    END
                ) / COUNT(pm.product_id),
                2
            )
        END AS increased_percent,

        ROUND(
            COALESCE(SUM(pm.august_revenue), 0),
            2
        ) AS august_revenue,

        CASE
            WHEN COALESCE(SUM(pm.august_revenue), 0) = 0 THEN NULL
            ELSE ROUND(
                100.0 * SUM(
                    CASE
                        WHEN pm.has_increase = 1 THEN pm.august_revenue
                        ELSE 0
                    END
                ) / SUM(pm.august_revenue),
                2
            )
        END AS increased_revenue_share

    FROM suppliers AS s

    LEFT JOIN product_metrics AS pm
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

        SUM(
            CASE
                WHEN pm.has_increase = 1 THEN 1
                ELSE 0
            END
        ) AS increased_products,

        CASE
            WHEN COUNT(pm.product_id) = 0 THEN NULL
            ELSE ROUND(
                100.0 * SUM(
                    CASE
                        WHEN pm.has_increase = 1 THEN 1
                        ELSE 0
                    END
                ) / COUNT(pm.product_id),
                2
            )
        END AS increased_percent,

        ROUND(
            COALESCE(SUM(pm.august_revenue), 0),
            2
        ) AS august_revenue,

        CASE
            WHEN COALESCE(SUM(pm.august_revenue), 0) = 0 THEN NULL
            ELSE ROUND(
                100.0 * SUM(
                    CASE
                        WHEN pm.has_increase = 1 THEN pm.august_revenue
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

SELECT
    report_type,
    group_name,
    total_products,
    increased_products,
    increased_percent,
    august_revenue,
    increased_revenue_share

FROM supplier_report

UNION ALL

SELECT
    report_type,
    group_name,
    total_products,
    increased_products,
    increased_percent,
    august_revenue,
    increased_revenue_share

FROM category_report

ORDER BY
    report_type,
    group_name;\n    """,
    "Q7": """\nWITH selected_products AS (
    SELECT DISTINCT
        new_price.product_id

    FROM price_history AS new_price

    JOIN price_history AS old_price
        ON new_price.product_id = old_price.product_id
       AND old_price.valid_from = (
            SELECT MAX(previous_price.valid_from)
            FROM price_history AS previous_price
            WHERE previous_price.product_id = new_price.product_id
              AND previous_price.valid_from < new_price.valid_from
       )

    WHERE new_price.valid_from >= '2026-09-01'
      AND new_price.valid_from < '2026-10-01'
      AND new_price.unit_price > old_price.unit_price
),

all_stores AS (
    SELECT DISTINCT
        store_id
    FROM orders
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
        st.store_id,

        COALESCE(ss.august_units, 0) AS august_units,
        COALESCE(ss.october_units, 0) AS october_units,

        CASE
            WHEN COALESCE(ss.august_units, 0) = 0 THEN NULL
            ELSE ROUND(
                100.0 * (
                    COALESCE(ss.october_units, 0) - ss.august_units
                ) / ss.august_units,
                2
            )
        END AS units_change_percent

    FROM all_stores AS st

    LEFT JOIN store_sales AS ss
        ON ss.store_id = st.store_id
)

SELECT
    store_id,
    august_units,
    october_units,
    units_change_percent

FROM store_comparison

ORDER BY
    CASE
        WHEN units_change_percent IS NULL THEN 1
        ELSE 0
    END,
    units_change_percent ASC,
    store_id;\n    """,
}


if __name__ == "__main__":
    con = connect_db()

    try:
        for name, sql in QUERIES.items():
            print(f"\\n{name}:")
            result = pd.read_sql_query(sql, con)

            if result.empty:
                print("No rows returned.")
            else:
                print(
                    tabulate(
                        result,
                        headers="keys",
                        tablefmt="grid",
                        showindex=False,
                        missingval="NULL",
                    )
                )

            print(f"Returned rows: {len(result)}")
    finally:
        con.close()
