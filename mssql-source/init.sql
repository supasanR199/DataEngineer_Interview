-- ============================================================
-- SalesDB Initialization Script
-- ============================================================

IF NOT EXISTS (SELECT name FROM sys.databases WHERE name = 'SalesDB')
BEGIN
    CREATE DATABASE SalesDB;
END
GO

USE SalesDB;
GO

-- ── Table: dbo.Orders ────────────────────────────────────────
IF NOT EXISTS (
    SELECT * FROM INFORMATION_SCHEMA.TABLES
    WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'Orders'
)
BEGIN
    CREATE TABLE dbo.Orders (
        OrderID     BIGINT          NOT NULL,
        CustomerID  INT             NOT NULL,
        OrderDate   DATETIME2(3)    NOT NULL,
        TotalAmount DECIMAL(18,2)   NOT NULL,
        Status      VARCHAR(20)     NOT NULL
                    CONSTRAINT CHK_Orders_Status
                        CHECK (Status IN ('Pending','Completed','Cancelled','Refunded')),
        UpdatedAt   DATETIME2(3)    NOT NULL    DEFAULT SYSUTCDATETIME(),
        CreatedAt   DATETIME2(3)    NOT NULL    DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_Orders PRIMARY KEY (OrderID)
    );

    -- Supports incremental extraction by UpdatedAt watermark
    CREATE INDEX IX_Orders_UpdatedAt  ON dbo.Orders (UpdatedAt);
    -- Supports partition-style queries by date
    CREATE INDEX IX_Orders_OrderDate  ON dbo.Orders (OrderDate);
    CREATE INDEX IX_Orders_Status     ON dbo.Orders (Status);

    PRINT 'Created table dbo.Orders';
END
GO

-- ── Table: dbo.OrderItems ────────────────────────────────────
IF NOT EXISTS (
    SELECT * FROM INFORMATION_SCHEMA.TABLES
    WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'OrderItems'
)
BEGIN
    CREATE TABLE dbo.OrderItems (
        OrderItemID BIGINT          NOT NULL,
        OrderID     BIGINT          NOT NULL,
        ProductID   INT             NOT NULL,
        Quantity    INT             NOT NULL    CONSTRAINT CHK_OrderItems_Qty CHECK (Quantity > 0),
        UnitPrice   DECIMAL(18,2)   NOT NULL    CONSTRAINT CHK_OrderItems_Price CHECK (UnitPrice > 0),
        CONSTRAINT PK_OrderItems PRIMARY KEY (OrderItemID),
        CONSTRAINT FK_OrderItems_Orders
            FOREIGN KEY (OrderID) REFERENCES dbo.Orders (OrderID)
    );

    CREATE INDEX IX_OrderItems_OrderID   ON dbo.OrderItems (OrderID);
    CREATE INDEX IX_OrderItems_ProductID ON dbo.OrderItems (ProductID);

    PRINT 'Created table dbo.OrderItems';
END
GO

PRINT 'SalesDB initialization complete.';
GO
