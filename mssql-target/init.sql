-- ============================================================
-- AnalyticsDB Initialization Script
-- Star Schema: FactOrders + FactOrderItems + Dimensions
-- ============================================================

IF NOT EXISTS (SELECT name FROM sys.databases WHERE name = 'AnalyticsDB')
BEGIN
    CREATE DATABASE AnalyticsDB;
END
GO

USE AnalyticsDB;
GO

-- ── DimDate ──────────────────────────────────────────────────
IF NOT EXISTS (
    SELECT * FROM INFORMATION_SCHEMA.TABLES
    WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'DimDate'
)
BEGIN
    CREATE TABLE dbo.DimDate (
        DateKey     INT         NOT NULL,   -- YYYYMMDD surrogate key
        FullDate    DATE        NOT NULL,
        DayOfWeek   TINYINT     NOT NULL,   -- 1=Sun..7=Sat
        DayName     VARCHAR(10) NOT NULL,
        Month       TINYINT     NOT NULL,
        MonthName   VARCHAR(10) NOT NULL,
        Quarter     TINYINT     NOT NULL,
        Year        SMALLINT    NOT NULL,
        IsWeekend   BIT         NOT NULL,
        CONSTRAINT PK_DimDate PRIMARY KEY (DateKey)
    );

    -- Pre-populate 2020-01-01 to 2030-12-31
    DECLARE @d DATE = '2020-01-01';
    WHILE @d <= '2030-12-31'
    BEGIN
        INSERT INTO dbo.DimDate
            (DateKey, FullDate, DayOfWeek, DayName, Month, MonthName, Quarter, Year, IsWeekend)
        VALUES (
            CONVERT(INT, CONVERT(VARCHAR(8), @d, 112)),
            @d,
            DATEPART(WEEKDAY, @d),
            DATENAME(WEEKDAY, @d),
            MONTH(@d),
            DATENAME(MONTH, @d),
            DATEPART(QUARTER, @d),
            YEAR(@d),
            CASE WHEN DATEPART(WEEKDAY, @d) IN (1, 7) THEN 1 ELSE 0 END
        );
        SET @d = DATEADD(DAY, 1, @d);
    END;

    PRINT 'Created and populated DimDate (2020-2030)';
END
GO

-- ── DimCustomer (SCD Type 1 - latest only) ───────────────────
IF NOT EXISTS (
    SELECT * FROM INFORMATION_SCHEMA.TABLES
    WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'DimCustomer'
)
BEGIN
    CREATE TABLE dbo.DimCustomer (
        CustomerKey INT         NOT NULL    IDENTITY(1,1),
        CustomerID  INT         NOT NULL,
        LoadedAt    DATETIME2   NOT NULL    DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_DimCustomer      PRIMARY KEY (CustomerKey),
        CONSTRAINT UQ_DimCustomer_ID   UNIQUE (CustomerID)
    );
    PRINT 'Created table dbo.DimCustomer';
END
GO

-- ── DimProduct (SCD Type 1) ───────────────────────────────────
IF NOT EXISTS (
    SELECT * FROM INFORMATION_SCHEMA.TABLES
    WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'DimProduct'
)
BEGIN
    CREATE TABLE dbo.DimProduct (
        ProductKey  INT         NOT NULL    IDENTITY(1,1),
        ProductID   INT         NOT NULL,
        LoadedAt    DATETIME2   NOT NULL    DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_DimProduct    PRIMARY KEY (ProductKey),
        CONSTRAINT UQ_DimProduct_ID UNIQUE (ProductID)
    );
    PRINT 'Created table dbo.DimProduct';
END
GO

-- ── FactOrders ────────────────────────────────────────────────
-- Grain: one row per OrderID (latest status snapshot)
-- Late-arriving updates are handled by MERGE on OrderID
IF NOT EXISTS (
    SELECT * FROM INFORMATION_SCHEMA.TABLES
    WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'FactOrders'
)
BEGIN
    CREATE TABLE dbo.FactOrders (
        OrderKey        BIGINT          NOT NULL    IDENTITY(1,1),
        OrderID         BIGINT          NOT NULL,
        DateKey         INT             NOT NULL,
        CustomerKey     INT             NOT NULL,
        TotalAmount     DECIMAL(18,2)   NOT NULL,
        Status          VARCHAR(20)     NOT NULL,
        OrderDate       DATETIME2(3)    NOT NULL,
        UpdatedAt       DATETIME2(3)    NOT NULL,
        CreatedAt       DATETIME2(3)    NOT NULL,
        ETLLoadedAt     DATETIME2       NOT NULL    DEFAULT SYSUTCDATETIME(),
        ETLUpdatedAt    DATETIME2       NOT NULL    DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_FactOrders        PRIMARY KEY (OrderKey),
        CONSTRAINT UQ_FactOrders_Order  UNIQUE (OrderID),
        CONSTRAINT FK_FactOrders_Date   FOREIGN KEY (DateKey)       REFERENCES dbo.DimDate (DateKey),
        CONSTRAINT FK_FactOrders_Cust   FOREIGN KEY (CustomerKey)   REFERENCES dbo.DimCustomer (CustomerKey)
    );

    CREATE INDEX IX_FactOrders_DateKey     ON dbo.FactOrders (DateKey);
    CREATE INDEX IX_FactOrders_CustomerKey ON dbo.FactOrders (CustomerKey);
    CREATE INDEX IX_FactOrders_Status      ON dbo.FactOrders (Status);

    PRINT 'Created table dbo.FactOrders';
END
GO

-- ── FactOrderItems ────────────────────────────────────────────
-- Grain: one row per OrderItemID
-- Computed LineTotal persisted for analytics performance
IF NOT EXISTS (
    SELECT * FROM INFORMATION_SCHEMA.TABLES
    WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'FactOrderItems'
)
BEGIN
    CREATE TABLE dbo.FactOrderItems (
        OrderItemKey    BIGINT          NOT NULL    IDENTITY(1,1),
        OrderItemID     BIGINT          NOT NULL,
        OrderID         BIGINT          NOT NULL,
        DateKey         INT             NOT NULL,
        CustomerKey     INT             NOT NULL,
        ProductKey      INT             NOT NULL,
        Quantity        INT             NOT NULL,
        UnitPrice       DECIMAL(18,2)   NOT NULL,
        LineTotal       AS (CAST(Quantity AS DECIMAL(18,2)) * UnitPrice) PERSISTED,
        ETLLoadedAt     DATETIME2       NOT NULL    DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_FactOrderItems        PRIMARY KEY (OrderItemKey),
        CONSTRAINT UQ_FactOrderItems_Item   UNIQUE (OrderItemID),
        CONSTRAINT FK_FactOrderItems_Date   FOREIGN KEY (DateKey)       REFERENCES dbo.DimDate (DateKey),
        CONSTRAINT FK_FactOrderItems_Cust   FOREIGN KEY (CustomerKey)   REFERENCES dbo.DimCustomer (CustomerKey),
        CONSTRAINT FK_FactOrderItems_Prod   FOREIGN KEY (ProductKey)    REFERENCES dbo.DimProduct (ProductKey)
    );

    CREATE INDEX IX_FactOrderItems_OrderID    ON dbo.FactOrderItems (OrderID);
    CREATE INDEX IX_FactOrderItems_DateKey    ON dbo.FactOrderItems (DateKey);
    CREATE INDEX IX_FactOrderItems_ProductKey ON dbo.FactOrderItems (ProductKey);

    PRINT 'Created table dbo.FactOrderItems';
END
GO

-- ── ETLPipelineLog ────────────────────────────────────────────
-- Tracks each pipeline run: rows loaded, duration, errors
IF NOT EXISTS (
    SELECT * FROM INFORMATION_SCHEMA.TABLES
    WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'ETLPipelineLog'
)
BEGIN
    CREATE TABLE dbo.ETLPipelineLog (
        LogID               BIGINT          NOT NULL    IDENTITY(1,1),
        FlowRunID           VARCHAR(100)    NOT NULL,
        PipelineDate        DATE            NOT NULL,
        StartedAt           DATETIME2       NOT NULL    DEFAULT SYSUTCDATETIME(),
        FinishedAt          DATETIME2,
        Status              VARCHAR(20)     NOT NULL    DEFAULT 'RUNNING',
        OrdersExtracted     INT,
        OrdersLoaded        INT,
        OrderItemsExtracted INT,
        OrderItemsLoaded    INT,
        ErrorMessage        NVARCHAR(MAX),
        CONSTRAINT PK_ETLPipelineLog PRIMARY KEY (LogID)
    );

    CREATE INDEX IX_ETLPipelineLog_Date   ON dbo.ETLPipelineLog (PipelineDate);
    CREATE INDEX IX_ETLPipelineLog_Status ON dbo.ETLPipelineLog (Status);

    PRINT 'Created table dbo.ETLPipelineLog';
END
GO

PRINT 'AnalyticsDB initialization complete.';
GO
