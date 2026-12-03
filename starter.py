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

    "sample_products": """

        SELECT product_id, product_name, category

        FROM products

        LIMIT 5;

    """,

    "sample_suppliers": """

        SELECT supplier_id, supplier_name

        FROM suppliers

        LIMIT 5;

    """,

}

QUERIES.update({

    "Q2_A": """
        WITH price_events AS (
            SELECT
                new_price.product_id,
                CASE
                    WHEN new_price.unit_price > old_price.unit_price THEN 'Increase'
                    WHEN new_price.unit_price < old_price.unit_price THEN 'Decrease'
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
        GROUP BY event_type
        ORDER BY
            CASE event_type
                WHEN 'Increase' THEN 1
                WHEN 'Decrease' THEN 2
                WHEN 'No change' THEN 3
            END;
    """,

    "Q2_B": """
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
        ORDER BY
            increase_percent DESC,
            new_price.valid_from,
            p.product_id
        LIMIT 10;
    """,

    "Q3_A": """
        WITH boundary_prices AS (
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
                100.0 * (october_price - august_price) / august_price,
                2
            ) AS net_change_percent,
            CASE
                WHEN october_price > august_price THEN 'Increase'
                WHEN october_price < august_price THEN 'Decrease'
                ELSE 'No change'
            END AS net_change_type
        FROM boundary_prices
        ORDER BY product_id;
    """,

    "Q3_B": """
        WITH boundary_prices AS (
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
        )
        SELECT
            CASE
                WHEN october_price > august_price THEN 'Increase'
                WHEN october_price < august_price THEN 'Decrease'
                ELSE 'No change'
            END AS net_change_type,
            COUNT(*) AS product_count
        FROM boundary_prices
        GROUP BY net_change_type
        ORDER BY net_change_type;
    """,

    "Q3_C": """
        WITH boundary_prices AS (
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
                100.0 * (october_price - august_price) / august_price,
                2
            ) AS net_change_percent
        FROM boundary_prices
        WHERE august_price IS NOT NULL
          AND october_price IS NOT NULL
          AND october_price > august_price
        ORDER BY net_change_percent DESC, product_id
        LIMIT 5;
    """,

    "Q3_D": """
        WITH increased_products AS (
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
        WHERE bp.october_price <= bp.august_price
        ORDER BY bp.product_id;
    """

})


if __name__ == "__main__":

    con = connect_db()

    for name, sql in QUERIES.items():

        print(f"\n{name}:")

        result = pd.read_sql_query(sql, con)

        if result.empty:

            print("No rows returned.")

        else:

            print(tabulate(result, headers="keys", tablefmt="grid", showindex=False, missingval="NULL"))

        print(f"Returned rows: {len(result)}")

    con.close()