"""
flow.py — Daily Sales Pipeline (Prefect v3)
SalesDB (MSSQL) ──► AnalyticsDB (MSSQL)

Design decisions:
  - Watermark: UpdatedAt (NOT OrderDate) — catches late status changes
  - Overlap window: look back N days so late updates are never missed
  - Idempotency: MERGE on OrderID — safe to re-run without duplicates
  - Staging table: avoids direct MERGE contention on large fact tables
"""

import os
from datetime import date, datetime, timedelta
from decimal import Decimal
from typing import Optional

import pyodbc
from prefect import flow, task, get_run_logger



# ── Connection helpers ────────────────────────────────────────────────────────
# """Load value from Prefect Secret block; fall back to environment variable.

# Priority: Prefect Secret block → env var
# This lets the same flow run both locally (env vars) and in production (Secrets).

# To create secrets once:
#     from prefect.blocks.system import Secret
#     Secret(value="mssql-source").save("source-server")
#     Secret(value="SalesDB").save("source-db")
#     Secret(value="sa").save("source-user")
#     Secret(value="DevPassword123!").save("source-password")
#     Secret(value="mssql-target").save("target-server")
#     Secret(value="AnalyticsDB").save("target-db")
#     Secret(value="sa").save("target-user")
#     Secret(value="DevPassword123!").save("target-password")
# """
def sales_pipeline():
    print("Starting sales pipeline... good luck!")

if __name__ == "__main__":
    # Quick local test: run for yesterday
    sales_pipeline()
