# Data Engineer Interview Assignment

## Prefect + MSSQL: Daily Sales Data Pipeline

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

## ส่วนที่ 1: Design 

เขียนหรือวาดอธิบายในประเด็นต่อไปนี้:

### 1.1 Target Schema Design

ออกแบบ target schema ใน `AnalyticsDB` พร้อมเหตุผล
- จะใช้ dimension/fact (star schema) หรือแบบอื่น?
- ทำไมเลือกแบบนั้น?

### 1.2 Pipeline Flow

วาด flow ของ Prefect pipeline:
- มี tasks/flows อะไรบ้าง?
- แต่ละ task ทำอะไร?
- ลำดับการทำงานเป็นยังไง?

### 1.3 Late-Arriving Updates

อธิบายวิธีจัดการ requirement ข้อ 2 (late-arriving updates) ว่าจะทำยังไง?

---

## ส่วนที่ 2: Code 

เขียน Prefect flow จริงตาม design ข้างบน

### ข้อกำหนด

- **Prefect v3**
- ใช้ `pyodbc` หรือ `sqlalchemy` connect MSSQL (mock connection ได้ ไม่ต้องรันจริง)
- ต้องมีอย่างน้อย:
  - **Task แยก** สำหรับ extract / validate / load
  - **Retry policy + timeout**
  - **Error handling** ที่สมเหตุสมผล

---

## ส่วนที่ 3: Discussion


### 3.1 Performance Debugging

ถ้าวันหนึ่ง pipeline ใช้เวลา 4 ชั่วโมง (จากปกติ 30 นาที) จะ debug ยังไง?

### 3.2 Scaling

ถ้าต้องเพิ่ม pipeline อีก 50 ตัวคล้ายๆ กัน (ตารางอื่น) จะ scale Prefect deployment ยังไงให้ maintain ง่าย?

### 3.3 Real-Time Architecture

ถ้า business ขอข้อมูล near real-time (lag < 5 นาที) แทน daily batch จะเปลี่ยน architecture ยังไง? Prefect ยังเหมาะอยู่มั้ย?

---

## Submission Guidelines

- ส่งทั้ง 3 ส่วน (Design, Code, Discussion) ในรูปแบบที่อ่านง่าย
- Code ไม่จำเป็นต้องรันได้จริง แต่ต้องอ่านเข้าใจได้ และครอบคลุม requirements
- ถ้ามี assumption ให้ระบุชัดเจน
- โค้ดควรมี comment อธิบายส่วนสำคัญ

**Good luck! 🚀**