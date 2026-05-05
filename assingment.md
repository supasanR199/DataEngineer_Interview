# Data Engineer Interview Assignment

## Prefect + MSSQL: Daily Sales Data Pipeline

**ระยะเวลา:** 50 นาที (Design 15 + Code 25 + Discussion 10)

---

## Background

บริษัท e-commerce ต้องการสร้าง data pipeline เพื่อดึงข้อมูลยอดขายรายวันจาก operational database (MSSQL) ไปยัง analytics database (MSSQL อีกตัว) สำหรับใช้ทำ business reporting และ analytics

คุณได้รับมอบหมายให้ออกแบบและพัฒนา pipeline นี้โดยใช้ **Prefect** เป็น orchestrator

---

## Source System

**Database:** `SalesDB` (MSSQL)

### Schema

```sql
-- Table: dbo.Orders
OrderID         BIGINT PRIMARY KEY
CustomerID      INT
OrderDate       DATETIME2
TotalAmount     DECIMAL(18,2)
Status          VARCHAR(20)  -- 'Pending', 'Completed', 'Cancelled', 'Refunded'
UpdatedAt       DATETIME2    -- เปลี่ยนเมื่อ status เปลี่ยน
CreatedAt       DATETIME2

-- Table: dbo.OrderItems
OrderItemID     BIGINT PRIMARY KEY
OrderID         BIGINT
ProductID       INT
Quantity        INT
UnitPrice       DECIMAL(18,2)
```

### ปริมาณข้อมูล

- ~500,000 orders/วัน
- ~2,000,000 order items/วัน

---

## Target System

**Database:** `AnalyticsDB` (MSSQL)

> หมายเหตุ: คุณต้องออกแบบ schema ของ AnalyticsDB เอง

---

## Requirements

1. Pipeline ต้องรันทุกวัน เวลา **02:00 น.** ดึงข้อมูลของ "เมื่อวาน"
2. รองรับกรณี order ถูก **update ย้อนหลัง** (เช่น status เปลี่ยนจาก `Pending` เป็น `Cancelled` 3 วันหลังสั่ง)
3. ถ้า pipeline fail ต้อง **retry ได้โดยไม่เกิด duplicate** ใน target
4. ต้องมี **data quality check** ก่อน load เข้า target (อย่างน้อย 2 checks)
5. ถ้า source database ล่ม ต้อง **alert ทีม** และ pipeline ไม่ค้าง
6. ต้องมี **logging/monitoring** ที่ดูได้ว่าวันไหน load กี่ rows สำเร็จ/ล้มเหลว

---

## ส่วนที่ 1: Design (15 นาที)

เขียนหรือวาดอธิบายในประเด็นต่อไปนี้:

### 1.1 Target Schema Design

ออกแบบ target schema ใน `AnalyticsDB` พร้อมเหตุผล
- จะใช้ dimension/fact (star schema) หรือแบบอื่น?
- ทำไมเลือกแบบนั้น?
- ต้องมี surrogate keys ไหม? SCD แบบไหน?

### 1.2 Pipeline Flow

วาด flow ของ Prefect pipeline:
- มี tasks/flows อะไรบ้าง?
- แต่ละ task ทำอะไร?
- ลำดับการทำงานเป็นยังไง?

### 1.3 Late-Arriving Updates

อธิบายวิธีจัดการ requirement ข้อ 2 (late-arriving updates) ว่าจะทำยังไง?

---

## ส่วนที่ 2: Code (25 นาที)

เขียน Prefect flow จริงตาม design ข้างบน

### ข้อกำหนด

- ระบุชัดเจนว่าใช้ **Prefect v2 หรือ v3**
- ใช้ `pyodbc` หรือ `sqlalchemy` connect MSSQL (mock connection ได้ ไม่ต้องรันจริง)
- ต้องมีอย่างน้อย:
  - **Task แยก** สำหรับ extract / validate / load
  - **กลยุทธ์ idempotent load** (MERGE? DELETE+INSERT? อธิบาย trade-off)
  - **Retry policy + timeout**
  - **Error handling** ที่สมเหตุสมผล

---

## ส่วนที่ 3: Discussion (10 นาที)

ตอบคำถามต่อไปนี้แบบปากเปล่า (หรือเขียนสั้นๆ):

### 3.1 Performance Debugging

ถ้าวันหนึ่ง pipeline ใช้เวลา 4 ชั่วโมง (จากปกติ 30 นาที) จะ debug ยังไง?

### 3.2 Scaling

ถ้าต้องเพิ่ม pipeline อีก 50 ตัวคล้ายๆ กัน (ตารางอื่น) จะ scale Prefect deployment ยังไงให้ maintain ง่าย?

### 3.3 MERGE Trade-offs

ทำไมเลือก MERGE (หรือไม่เลือก)? ใน MSSQL การใช้ MERGE มีข้อควรระวังอะไรบ้าง?

### 3.4 Real-Time Architecture

ถ้า business ขอข้อมูล near real-time (lag < 5 นาที) แทน daily batch จะเปลี่ยน architecture ยังไง? Prefect ยังเหมาะอยู่มั้ย?

---

## เกณฑ์การให้คะแนน

| หัวข้อ | คะแนน | สิ่งที่มองหา |
|---|---|---|
| **Schema design** | 15 | เข้าใจ star schema, surrogate keys, SCD; หรือถ้าใช้แบบอื่นต้องมีเหตุผลที่ดี |
| **Incremental & late updates** | 20 | ใช้ `UpdatedAt` watermark, จัดการ overlap window, ไม่ใช่แค่ filter `OrderDate` |
| **Idempotency** | 15 | MERGE/UPSERT ที่ถูกต้อง หรือ staging + swap; เข้าใจว่าทำไม INSERT เฉยๆ ไม่ปลอดภัย |
| **Prefect best practices** | 15 | task vs flow แยกถูก, retries, timeouts, logging, parameterization |
| **Data quality** | 10 | row count, null check, referential integrity, duplicate check — ไม่ใช่แค่ check ว่ามีข้อมูลมั้ย |
| **Error handling & alerting** | 10 | distinguish source down vs data issue, ใช้ Prefect notification/state hooks |
| **Discussion answers** | 15 | คิดเชิง trade-off ได้ ไม่ใช่ตอบสูตรสำเร็จ |
| **รวม** | **100** | |

---

## Submission Guidelines

- ส่งทั้ง 3 ส่วน (Design, Code, Discussion) ในรูปแบบที่อ่านง่าย
- Code ไม่จำเป็นต้องรันได้จริง แต่ต้องอ่านเข้าใจได้ และครอบคลุม requirements
- ถ้ามี assumption ให้ระบุชัดเจน
- โค้ดควรมี comment อธิบายส่วนสำคัญ

**Good luck! 🚀**