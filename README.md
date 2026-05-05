# Data Engineer Interview — Daily Sales Pipeline

Prefect v3 + MSSQL pipeline: ดึงข้อมูล `SalesDB` → load เข้า `AnalyticsDB` ทุกวัน

---

## Requirements

| Tool | Version |
|------|---------|
| Docker + Docker Compose | >= 24 |
| Python | 3.12 |
| uv (package manager) | latest |

---

## Project Structure

```
.
├── docker-compose.yml       # orchestrate ทุก service
├── Makefile                 # คำสั่งลัด
├── prefect-flow/            # flow code + deployment
│   ├── flow.py              # Prefect pipeline หลัก
│   ├── deploy.py            # สร้าง work pool + register deployment
│   ├── worker_start.sh      # entrypoint ของ prefect-worker container
│   ├── Dockerfile           # Python 3.11 + ODBC Driver 18
│   └── requirements.txt
├── mssql-source/            # SalesDB (source)
│   └── init.sql             # Orders, OrderItems schema
├── mssql-target/            # AnalyticsDB (target)
│   └── init.sql             # Star schema + ETLPipelineLog
└── simulator/               # สร้าง test data
    └── simulate_data.py
```

---

## Quick Start

### 1. Clone & เข้า directory

```bash
git clone <repo-url>
cd DataEngineer_Interview
```

### 2. ติดตั้ง Python dependencies (local dev)

```bash
uv sync
# หรือ
pip install -r prefect-flow/requirements.txt
```

### 3. เปิด Docker แล้ว start ทุก service

```bash
docker compose up -d --build
```

รอประมาณ **60–90 วินาที** ให้ SQL Server initialize เสร็จ

```bash
# ดู status ทุก service
docker compose ps

# ดู log รวม
docker compose logs -f

# ดู log เฉพาะ simulator (จะเห็น data generation progress)
docker compose logs -f data-simulator
```

### 4. ตรวจสอบว่า data ถูก simulate แล้ว

```bash
docker compose logs data-simulator | tail -20
# ควรเห็น: "Done! Total: 14,000 orders, ..."
```

---

## เชื่อมต่อ Prefect API (local)

ก่อนรัน `flow.py` หรือ `deploy.py` บน local ต้อง set:

```bash
export PREFECT_API_URL=http://localhost:4200/api
```

หรือ set แบบถาวร:

```bash
prefect config set PREFECT_API_URL=http://localhost:4200/api
```

Prefect UI เปิดได้ที่ **http://localhost:4200**

---

## รัน Pipeline

### วิธีที่ 1 — รันใน container (แนะนำ)

```bash
# รัน flow สำหรับ yesterday
docker compose exec prefect-worker python /app/flow.py

# รัน flow สำหรับวันที่ระบุ
docker compose exec prefect-worker python -c "
from flow import sales_pipeline
from datetime import date
sales_pipeline(pipeline_date=date(2026, 5, 5))
"
```

### วิธีที่ 2 — Deploy แล้วรันผ่าน Prefect UI

```bash
# build image + register deployment (ทำครั้งเดียว)
docker compose exec prefect-worker python /app/deploy.py

# หลังจากนั้น trigger ผ่าน UI ได้เลย
open http://localhost:4200  # Deployments → daily-sales-pipeline → Run
```

---

## ตรวจสอบข้อมูล

```bash
# Summary ใน SalesDB (source)
docker exec mssql-source \
  /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'DevPassword123!' -d SalesDB -C \
  -Q "SELECT CAST(OrderDate AS DATE) AS Date, COUNT(*) AS Orders FROM dbo.Orders GROUP BY CAST(OrderDate AS DATE) ORDER BY Date"

# Summary ใน AnalyticsDB (target)
docker exec mssql-target \
  /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'DevPassword123!' -d AnalyticsDB -C \
  -Q "SELECT CAST(OrderDate AS DATE) AS Date, COUNT(*) AS Orders FROM dbo.FactOrders GROUP BY CAST(OrderDate AS DATE) ORDER BY Date"

# ETL run log
docker exec mssql-target \
  /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'DevPassword123!' -d AnalyticsDB -C \
  -Q "SELECT TOP 10 PipelineDate, Status, OrdersLoaded, FinishedAt FROM dbo.ETLPipelineLog ORDER BY StartedAt DESC"
```

หรือใช้ Makefile shortcuts:

```bash
make check-source   # summary SalesDB
make check-target   # summary AnalyticsDB
make check-log      # ETL run log
```

---

## Database Connections

| Database | Host | Port | Database | User | Password |
|----------|------|------|----------|------|----------|
| SalesDB (source) | localhost | 1433 | SalesDB | sa | DevPassword123! |
| AnalyticsDB (target) | localhost | 1434 | AnalyticsDB | sa | DevPassword123! |

เชื่อมต่อด้วย SSMS, Azure Data Studio หรือ DBeaver ได้เลย

---

## Prefect Secrets (optional)

เก็บ credentials ใน Prefect Secret block แทน env var:

```python
from prefect.blocks.system import Secret

Secret(value="mssql-source").save("source-server")
Secret(value="SalesDB").save("source-db")
Secret(value="sa").save("source-user")
Secret(value="DevPassword123!").save("source-password")

Secret(value="mssql-target").save("target-server")
Secret(value="AnalyticsDB").save("target-db")
Secret(value="sa").save("target-user")
Secret(value="DevPassword123!").save("target-password")
```

`flow.py` จะลอง load จาก Secret ก่อน ถ้าไม่มีค่อย fallback ไปหา env var

---

## Teardown

```bash
# หยุด containers
docker compose down

# หยุด + ลบ volumes (ลบ data ทั้งหมด)
docker compose down -v
```
