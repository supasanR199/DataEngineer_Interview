.PHONY: up down reset logs simulate run-flow status connect-source connect-target

# ── Environment ───────────────────────────────────────────────────────────────

up:
	docker compose up -d --build
	@echo ""
	@echo "Services starting... wait ~60s for SQL Server to initialize."
	@echo "  Prefect UI : http://localhost:4200"
	@echo "  Source DB  : localhost:1433  (SalesDB)"
	@echo "  Target DB  : localhost:1434  (AnalyticsDB)"

down:
	docker compose down

reset:
	docker compose down -v
	docker compose up -d --build

logs:
	docker compose logs -f

logs-sim:
	docker compose logs -f data-simulator

logs-worker:
	docker compose logs -f prefect-worker

status:
	docker compose ps

# ── Data ──────────────────────────────────────────────────────────────────────

simulate:
	docker compose run --rm data-simulator python simulate_data.py

# ── Pipeline ──────────────────────────────────────────────────────────────────

run-flow:
	docker compose exec prefect-worker python /app/flow.py

# Run for a specific date: make run-date DATE=2026-05-05
run-date:
	docker compose exec prefect-worker python -c "\
from flow import sales_pipeline; \
from datetime import date; \
sales_pipeline(pipeline_date=date.fromisoformat('$(DATE)'))"

# ── Database connections (requires sqlcmd installed locally) ──────────────────

connect-source:
	docker exec -it mssql-source \
	  /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'DevPassword123!' -d SalesDB -C

connect-target:
	docker exec -it mssql-target \
	  /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'DevPassword123!' -d AnalyticsDB -C

# ── Quick data check ──────────────────────────────────────────────────────────

check-source:
	docker exec mssql-source \
	  /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'DevPassword123!' -d SalesDB -C \
	  -Q "SELECT CAST(OrderDate AS DATE) AS Date, COUNT(*) AS Orders, SUM(TotalAmount) AS Revenue \
	      FROM dbo.Orders GROUP BY CAST(OrderDate AS DATE) ORDER BY Date"

check-target:
	docker exec mssql-target \
	  /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'DevPassword123!' -d AnalyticsDB -C \
	  -Q "SELECT CAST(fo.OrderDate AS DATE) AS Date, COUNT(*) AS Orders, SUM(fo.TotalAmount) AS Revenue \
	      FROM dbo.FactOrders fo GROUP BY CAST(fo.OrderDate AS DATE) ORDER BY Date"

check-log:
	docker exec mssql-target \
	  /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'DevPassword123!' -d AnalyticsDB -C \
	  -Q "SELECT TOP 10 FlowRunID, PipelineDate, Status, OrdersLoaded, FinishedAt \
	      FROM dbo.ETLPipelineLog ORDER BY StartedAt DESC"
