"""
simulate_data.py — Generate synthetic sales data in SalesDB.

Generates ORDERS_PER_DAY orders × DAYS_TO_GENERATE days.
Also simulates late-arriving status updates (orders from 3-6 days ago
that still have UpdatedAt = "now") to test the pipeline's late-update logic.
"""

import os
import random
import time
from datetime import datetime, timedelta
from decimal import Decimal

import pyodbc

# ── Config from env ──────────────────────────────────────────────────────────
SERVER    = os.environ.get("SOURCE_SERVER",   "localhost")
DATABASE  = os.environ.get("SOURCE_DB",       "SalesDB")
USER      = os.environ.get("SOURCE_USER",     "sa")
PASSWORD  = os.environ.get("SOURCE_PASSWORD", "DevPassword123!")

ORDERS_PER_DAY    = int(os.environ.get("ORDERS_PER_DAY",    "2000"))
DAYS_TO_GENERATE  = int(os.environ.get("DAYS_TO_GENERATE",  "7"))
LATE_UPDATE_RATE  = float(os.environ.get("LATE_UPDATE_RATE", "0.05"))  # 5%

CONN_STR = (
    f"DRIVER={{ODBC Driver 18 for SQL Server}};"
    f"SERVER={SERVER};"
    f"DATABASE={DATABASE};"
    f"UID={USER};"
    f"PWD={PASSWORD};"
    f"TrustServerCertificate=yes;"
    f"Connection Timeout=30;"
)

STATUS_POOL = ["Completed"] * 70 + ["Pending"] * 15 + ["Cancelled"] * 10 + ["Refunded"] * 5
CUSTOMER_POOL = list(range(1, 10_001))   # 10k unique customers
PRODUCT_POOL  = list(range(1, 1_001))    # 1k unique products

BATCH_SIZE = 500  # rows per executemany call


def wait_for_db() -> pyodbc.Connection:
    """Retry until SQL Server accepts connections AND Orders table exists."""
    for attempt in range(60):
        try:
            conn = pyodbc.connect(CONN_STR, timeout=10)
            # Confirm init script has run (table must exist)
            conn.cursor().execute("SELECT TOP 1 1 FROM dbo.Orders")
            print(f"[sim] Connected to {SERVER}/{DATABASE} on attempt {attempt + 1}")
            return conn
        except pyodbc.Error as exc:
            print(f"[sim] Waiting for database... ({attempt + 1}/60) — {exc}")
            time.sleep(5)
    raise RuntimeError("Could not connect to SalesDB after 5 minutes")


def insert_batches(cursor, sql: str, rows: list):
    for i in range(0, len(rows), BATCH_SIZE):
        cursor.executemany(sql, rows[i : i + BATCH_SIZE])


def generate_day(conn: pyodbc.Connection, target_date: datetime, order_id_start: int) -> tuple[int, int]:
    """Insert orders + items for one day. Returns (orders_count, items_count)."""
    cursor = conn.cursor()
    orders = []
    items  = []
    item_id = order_id_start * 20  # deterministic offset avoids collisions

    for i in range(ORDERS_PER_DAY):
        order_id    = order_id_start + i
        customer_id = random.choice(CUSTOMER_POOL)
        status      = random.choice(STATUS_POOL)

        # Randomize time within the day
        order_dt = target_date + timedelta(
            hours=random.randint(0, 23),
            minutes=random.randint(0, 59),
            seconds=random.randint(0, 59),
        )

        # For terminal statuses, UpdatedAt may be hours/days after OrderDate
        if status in ("Cancelled", "Refunded"):
            updated_dt = order_dt + timedelta(hours=random.randint(2, 72))
        else:
            updated_dt = order_dt

        num_items   = max(1, round(random.gauss(4, 1.5)))
        total       = Decimal("0.00")
        order_items = []

        for _ in range(num_items):
            product_id = random.choice(PRODUCT_POOL)
            qty        = random.randint(1, 5)
            price      = Decimal(str(round(random.uniform(5.0, 500.0), 2)))
            total     += price * qty
            order_items.append((item_id, order_id, product_id, qty, price))
            item_id += 1

        orders.append((order_id, customer_id, order_dt, total, status, updated_dt, order_dt))
        items.extend(order_items)

    insert_batches(
        cursor,
        "INSERT INTO dbo.Orders (OrderID,CustomerID,OrderDate,TotalAmount,Status,UpdatedAt,CreatedAt)"
        " VALUES (?,?,?,?,?,?,?)",
        orders,
    )
    insert_batches(
        cursor,
        "INSERT INTO dbo.OrderItems (OrderItemID,OrderID,ProductID,Quantity,UnitPrice)"
        " VALUES (?,?,?,?,?)",
        items,
    )
    conn.commit()
    return len(orders), len(items)


def simulate_late_updates(conn: pyodbc.Connection, today: datetime) -> int:
    """
    Mimic real-world scenario: some Pending orders from 3-6 days ago
    change status today (late-arriving updates).
    This tests that the pipeline uses UpdatedAt watermark, not just OrderDate.
    """
    cursor = conn.cursor()

    window_start = today - timedelta(days=6)
    window_end   = today - timedelta(days=2)
    n_updates    = int(ORDERS_PER_DAY * DAYS_TO_GENERATE * LATE_UPDATE_RATE)

    cursor.execute(
        """
        SELECT TOP (?) OrderID
        FROM  dbo.Orders
        WHERE Status    = 'Pending'
          AND OrderDate >= ? AND OrderDate < ?
        ORDER BY NEWID()
        """,
        (n_updates, window_start, window_end),
    )
    order_ids = [row[0] for row in cursor.fetchall()]

    if not order_ids:
        return 0

    now = datetime.utcnow()
    updates = [
        (random.choice(["Completed", "Cancelled"]), now, oid)
        for oid in order_ids
    ]
    cursor.executemany(
        "UPDATE dbo.Orders SET Status=?, UpdatedAt=? WHERE OrderID=?",
        updates,
    )
    conn.commit()
    return len(order_ids)


def print_summary(conn: pyodbc.Connection):
    cursor = conn.cursor()
    cursor.execute(
        """
        SELECT
            CAST(OrderDate AS DATE)                                  AS OrderDate,
            COUNT(*)                                                 AS Orders,
            SUM(TotalAmount)                                         AS Revenue,
            COUNT(CASE WHEN Status='Completed'  THEN 1 END)         AS Completed,
            COUNT(CASE WHEN Status='Pending'    THEN 1 END)         AS Pending,
            COUNT(CASE WHEN Status='Cancelled'  THEN 1 END)         AS Cancelled,
            COUNT(CASE WHEN Status='Refunded'   THEN 1 END)         AS Refunded,
            MAX(UpdatedAt)                                           AS LastUpdate
        FROM dbo.Orders
        GROUP BY CAST(OrderDate AS DATE)
        ORDER BY OrderDate
        """
    )
    rows = cursor.fetchall()

    print("\n" + "=" * 90)
    print(f"{'Date':<12} {'Orders':>7} {'Revenue (฿)':>14} {'Done':>6} {'Pend':>6} {'Canc':>6} {'Ref':>5} {'Last Update'}")
    print("-" * 90)
    for r in rows:
        print(
            f"{str(r[0]):<12} {r[1]:>7,} {float(r[2]):>14,.2f}"
            f" {r[3]:>6,} {r[4]:>6,} {r[5]:>6,} {r[6]:>5,}  {r[7]}"
        )
    print("=" * 90)

    cursor.execute("SELECT COUNT(*) FROM dbo.OrderItems")
    items_total = cursor.fetchone()[0]
    print(f"Total OrderItems: {items_total:,}")


def main():
    print(f"[sim] Config: {ORDERS_PER_DAY} orders/day × {DAYS_TO_GENERATE} days")
    conn = wait_for_db()

    # Idempotent: skip if data already exists
    cursor = conn.cursor()
    cursor.execute("SELECT COUNT(*) FROM dbo.Orders")
    if cursor.fetchone()[0] > 0:
        print("[sim] Data already exists — skipping generation.")
        print_summary(conn)
        conn.close()
        return

    today = datetime.utcnow().replace(hour=0, minute=0, second=0, microsecond=0)
    order_id_base = 1
    total_orders  = 0
    total_items   = 0

    for day_offset in range(DAYS_TO_GENERATE - 1, -1, -1):
        target_date = today - timedelta(days=day_offset)
        print(f"[sim] Generating {ORDERS_PER_DAY:,} orders for {target_date.date()} ...", end=" ", flush=True)

        o, i = generate_day(conn, target_date, order_id_base)
        order_id_base += ORDERS_PER_DAY
        total_orders  += o
        total_items   += i
        print(f"done ({o:,} orders, {i:,} items)")

    # Simulate late updates AFTER all days are inserted
    late_count = simulate_late_updates(conn, today)
    print(f"\n[sim] Applied {late_count:,} late status updates (Pending → Completed/Cancelled)")

    print_summary(conn)
    print(f"\n[sim] Done! Total: {total_orders:,} orders, {total_items:,} items")
    conn.close()


if __name__ == "__main__":
    main()
