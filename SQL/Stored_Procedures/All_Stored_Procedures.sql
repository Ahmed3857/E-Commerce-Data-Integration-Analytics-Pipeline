-- =========================================
-- Gold Layer Load Procedures
-- Loads Gold dimensions and the fact table from the staging (stg) schema
-- =========================================

-- =========================================
-- gold.usp_LoadDimCustomer
-- Full reload of DimCustomer from stg.customers (FactSales must be empty)
-- =========================================
CREATE OR ALTER PROCEDURE gold.usp_LoadDimCustomer
AS
BEGIN
    -- Suppress row counts and roll back automatically on runtime errors
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- FactSales must be empty before refreshing dimensions
        IF EXISTS (SELECT 1 FROM gold.FactSales)
        BEGIN
            THROW 50001,
            'Clear FactSales before reloading DimCustomer.',
            1;
        END;

        -- Remove previous dimension data
        DELETE FROM gold.DimCustomer;

        -- Reset Surrogate Key
        DBCC CHECKIDENT ('gold.DimCustomer', RESEED, 0);

        -- Load transformed customer data
        INSERT INTO gold.DimCustomer
        (
            CustomerID,
            CustomerUniqueID,
            ZipCodePrefix,
            City,
            State,
            Latitude,
            Longitude
        )
        SELECT
            k.cid,
            k.uid,
            z.zip_prefix,
            NULLIF(LOWER(LTRIM(RTRIM(c.customer_city))), ''),
            UPPER(LTRIM(RTRIM(c.customer_state))),
            g.lat,
            g.lng

        FROM stg.customers c

        -- Normalize business keys (trim and lowercase)
        CROSS APPLY
        (
            SELECT
                LOWER(LTRIM(RTRIM(c.customer_id))) AS cid,
                LOWER(LTRIM(RTRIM(c.customer_unique_id))) AS uid
        ) k

        -- Standardize zip code to 5 digits
        CROSS APPLY
        (
            SELECT
                RIGHT(
                    '00000' +
                    LTRIM(RTRIM(CAST(c.customer_zip_code_prefix AS VARCHAR(10)))),
                    5
                ) AS zip_prefix
        ) z

        -- Add geolocation by zip prefix
        LEFT JOIN stg.geo_zip g
            ON g.zip_prefix = z.zip_prefix

        -- Exclude records with missing keys
        WHERE
            k.cid IS NOT NULL
            AND k.uid IS NOT NULL;

        COMMIT TRANSACTION;

        -- Return loading result
        SELECT
            'DimCustomer' AS TableName,
            COUNT(*) AS LoadedRows
        FROM gold.DimCustomer;

    END TRY

    BEGIN CATCH

        -- Roll back any open transaction and re-throw the error
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH
END;



-- Verify the procedure exists
SELECT
    ROUTINE_SCHEMA,
    ROUTINE_NAME
FROM INFORMATION_SCHEMA.ROUTINES
WHERE ROUTINE_SCHEMA = 'gold'
  AND ROUTINE_NAME = 'usp_LoadDimCustomer';






-- =========================================
-- 1. List all Gold tables
-- =========================================

SELECT
    s.name AS SchemaName,
    t.name AS TableName
FROM sys.tables t
JOIN sys.schemas s
    ON t.schema_id = s.schema_id
WHERE s.name = 'gold'
ORDER BY t.name;


-- =========================================
-- 2. Inspect Gold table columns
-- =========================================

SELECT
    s.name AS SchemaName,
    t.name AS TableName,
    c.column_id AS ColumnOrder,
    c.name AS ColumnName,
    ty.name AS DataType,
    c.max_length AS MaxLength,
    c.is_nullable AS IsNullable,
    c.is_identity AS IsIdentity
FROM sys.tables t
JOIN sys.schemas s
    ON t.schema_id = s.schema_id
JOIN sys.columns c
    ON t.object_id = c.object_id
JOIN sys.types ty
    ON c.user_type_id = ty.user_type_id
WHERE s.name = 'gold'
ORDER BY t.name, c.column_id;


-- =========================================
-- 3. Check row counts
-- =========================================

SELECT
    s.name AS SchemaName,
    t.name AS TableName,
    SUM(p.rows) AS TotalRows
FROM sys.tables t
JOIN sys.schemas s
    ON t.schema_id = s.schema_id
JOIN sys.partitions p
    ON t.object_id = p.object_id
WHERE s.name = 'gold'
    AND p.index_id IN (0, 1)
GROUP BY s.name, t.name
ORDER BY t.name;








-- =========================================
-- gold.usp_LoadDimProduct
-- Incremental load of DimProduct from stg.products (update existing, insert new)
-- =========================================
CREATE OR ALTER PROCEDURE gold.usp_LoadDimProduct
AS
BEGIN
    -- Suppress row counts and roll back automatically on runtime errors
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Prepare source data and remove duplicate ProductIDs
        SELECT
            ProductID,
            CategoryName,
            CategoryEnglish,
            WeightG,
            LengthCm,
            HeightCm,
            WidthCm,
            VolumeCm3
        INTO #ProductSource
        FROM
        (
            SELECT
                LOWER(LTRIM(RTRIM(p.product_id))) AS ProductID,

                NULLIF(
                    LTRIM(RTRIM(p.product_category_name)), ''
                ) AS CategoryName,

                NULLIF(
                    LTRIM(RTRIM(t.product_category_name_english)), ''
                ) AS CategoryEnglish,

                p.product_weight_g AS WeightG,
                p.product_length_cm AS LengthCm,
                p.product_height_cm AS HeightCm,
                p.product_width_cm AS WidthCm,

                -- Calculate volume when all dimensions are available
                CASE
                    WHEN p.product_length_cm IS NOT NULL
                     AND p.product_height_cm IS NOT NULL
                     AND p.product_width_cm IS NOT NULL
                    THEN p.product_length_cm
                       * p.product_height_cm
                       * p.product_width_cm
                    ELSE NULL
                END AS VolumeCm3,

                -- Keep one row per ProductID
                ROW_NUMBER() OVER
                (
                    PARTITION BY LOWER(LTRIM(RTRIM(p.product_id)))
                    ORDER BY p.product_id
                ) AS rn

            FROM stg.products p

            -- Add English category names
            LEFT JOIN stg.product_category_name_translation t
                ON LTRIM(RTRIM(p.product_category_name))
                 = LTRIM(RTRIM(t.product_category_name))

            WHERE NULLIF(LTRIM(RTRIM(p.product_id)), '') IS NOT NULL
        ) AS SourceData
        WHERE rn = 1;

        -- Update existing products without changing their keys
        UPDATE d
        SET
            d.CategoryName = s.CategoryName,
            d.CategoryEnglish = s.CategoryEnglish,
            d.WeightG = s.WeightG,
            d.LengthCm = s.LengthCm,
            d.HeightCm = s.HeightCm,
            d.WidthCm = s.WidthCm,
            d.VolumeCm3 = s.VolumeCm3
        FROM gold.DimProduct d
        INNER JOIN #ProductSource s
            ON d.ProductID = s.ProductID;

        -- Insert new products only
        INSERT INTO gold.DimProduct
        (
            ProductID,
            CategoryName,
            CategoryEnglish,
            WeightG,
            LengthCm,
            HeightCm,
            WidthCm,
            VolumeCm3
        )
        SELECT
            s.ProductID,
            s.CategoryName,
            s.CategoryEnglish,
            s.WeightG,
            s.LengthCm,
            s.HeightCm,
            s.WidthCm,
            s.VolumeCm3
        FROM #ProductSource s
        WHERE NOT EXISTS
        (
            SELECT 1
            FROM gold.DimProduct d
            WHERE d.ProductID = s.ProductID
        );

        COMMIT TRANSACTION;

        -- Return loading results
        SELECT
            'DimProduct' AS TableName,
            COUNT(*) AS TotalRows
        FROM gold.DimProduct;

    END TRY
    BEGIN CATCH

        -- Roll back any open transaction and re-throw the error
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH
END;



-- Run the procedure
EXEC gold.usp_LoadDimProduct;



-- =========================================
-- gold.usp_LoadDimSeller
-- Incremental load of DimSeller from stg.sellers (update existing, insert new)
-- =========================================
CREATE OR ALTER PROCEDURE gold.usp_LoadDimSeller
AS
BEGIN
    -- Suppress row counts and roll back automatically on runtime errors
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Prepare source data
        SELECT
            SellerID,
            ZipCodePrefix,
            City,
            State,
            Latitude,
            Longitude
        INTO #SellerSource
        FROM
        (
            SELECT
                LOWER(LTRIM(RTRIM(s.seller_id))) AS SellerID,

                -- Standardize zip code to 5 digits
                RIGHT(
                    '00000' +
                    LTRIM(RTRIM(s.seller_zip_code_prefix)),
                    5
                ) AS ZipCodePrefix,

                NULLIF(
                    LOWER(LTRIM(RTRIM(
                        COALESCE(f.clean_city, s.seller_city)
                    ))),
                    ''
                ) AS City,

                UPPER(LTRIM(RTRIM(s.seller_state))) AS State,

                g.lat AS Latitude,
                g.lng AS Longitude,

                -- Keep one row per SellerID
                ROW_NUMBER() OVER
                (
                    PARTITION BY
                        LOWER(LTRIM(RTRIM(s.seller_id)))
                    ORDER BY s.seller_id
                ) AS rn

            FROM stg.sellers s

            -- Apply city name corrections
            LEFT JOIN stg.seller_city_fix f
                ON LOWER(LTRIM(RTRIM(s.seller_city)))
                 = LOWER(LTRIM(RTRIM(f.raw_city)))

            -- Add geolocation by zip prefix
            LEFT JOIN stg.geo_zip g
                ON g.zip_prefix =
                    RIGHT(
                        '00000' +
                        LTRIM(RTRIM(s.seller_zip_code_prefix)),
                        5
                    )

            WHERE NULLIF(
                LTRIM(RTRIM(s.seller_id)), ''
            ) IS NOT NULL

        ) AS SourceData
        WHERE rn = 1;

        -- Update existing sellers
        UPDATE d
        SET
            d.ZipCodePrefix = s.ZipCodePrefix,
            d.City = s.City,
            d.State = s.State,
            d.Latitude = s.Latitude,
            d.Longitude = s.Longitude
        FROM gold.DimSeller d
        INNER JOIN #SellerSource s
            ON d.SellerID = s.SellerID;

        -- Insert new sellers
        INSERT INTO gold.DimSeller
        (
            SellerID,
            ZipCodePrefix,
            City,
            State,
            Latitude,
            Longitude
        )
        SELECT
            s.SellerID,
            s.ZipCodePrefix,
            s.City,
            s.State,
            s.Latitude,
            s.Longitude
        FROM #SellerSource s
        WHERE NOT EXISTS
        (
            SELECT 1
            FROM gold.DimSeller d
            WHERE d.SellerID = s.SellerID
        );

        COMMIT TRANSACTION;

        -- Return loading results
        SELECT
            'DimSeller' AS TableName,
            COUNT(*) AS TotalRows,
            COUNT(DISTINCT SellerID) AS UniqueSellers
        FROM gold.DimSeller;

    END TRY
    BEGIN CATCH

        -- Roll back any open transaction and re-throw the error
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH
END;


-- Test 1: Run the procedure
EXEC gold.usp_LoadDimSeller;



-- Test 2: Check seller count and duplicates
SELECT
    COUNT(*) AS TotalSellers,
    COUNT(DISTINCT SellerID) AS UniqueSellers
FROM gold.DimSeller;



-- Test 3: Inspect sample data
SELECT TOP 10
    SellerKey,
    SellerID,
    ZipCodePrefix,
    City,
    State,
    Latitude,
    Longitude
FROM gold.DimSeller
ORDER BY SellerKey;



-- Test 4: Rerun the procedure to confirm it is repeatable

EXEC gold.usp_LoadDimSeller;

SELECT COUNT(*) AS TotalSellers
FROM gold.DimSeller;



-- Test 5: Validate FactSales references to DimSeller
SELECT
    COUNT(*) AS TotalSales,
    COUNT(*) - COUNT(d.SellerKey) AS MissingSellerReferences
FROM gold.FactSales f
LEFT JOIN gold.DimSeller d
    ON f.SellerKey = d.SellerKey;








-- =========================================
-- gold.usp_LoadDimOrderDetails
-- Incremental load of DimOrderDetails from stg.orders and stg.order_payments
-- =========================================

CREATE OR ALTER PROCEDURE gold.usp_LoadDimOrderDetails
AS
BEGIN
    -- Suppress row counts and roll back automatically on runtime errors
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Aggregate payment information per order
        ;WITH PaymentSummary AS
        (
            SELECT
                order_id,
                COUNT(*) AS PaymentCount,
                MAX(payment_installments) AS PaymentInstallments
            FROM stg.order_payments
            GROUP BY order_id
        ),

        -- Select the payment type with the highest value
        RankedPayments AS
        (
            SELECT
                order_id,
                payment_type,
                ROW_NUMBER() OVER
                (
                    PARTITION BY order_id
                    ORDER BY
                        payment_value DESC,
                        payment_sequential ASC
                ) AS rn
            FROM stg.order_payments
        ),

        -- Prepare one record per order
        OrderSource AS
        (
            SELECT
                LOWER(LTRIM(RTRIM(o.order_id))) AS OrderID,

                COALESCE(
                    NULLIF(
                        LOWER(LTRIM(RTRIM(o.order_status))), ''
                    ),
                    'unknown'
                ) AS OrderStatus,

                COALESCE(
                    NULLIF(
                        LOWER(LTRIM(RTRIM(rp.payment_type))), ''
                    ),
                    'unknown'
                ) AS PaymentType,

                ps.PaymentInstallments,

                CAST(
                    COALESCE(ps.PaymentCount, 0)
                    AS TINYINT
                ) AS PaymentCount,

                ROW_NUMBER() OVER
                (
                    PARTITION BY
                        LOWER(LTRIM(RTRIM(o.order_id)))
                    ORDER BY o.order_id
                ) AS rn

            FROM stg.orders o

            LEFT JOIN PaymentSummary ps
                ON ps.order_id = o.order_id

            LEFT JOIN RankedPayments rp
                ON rp.order_id = o.order_id
                AND rp.rn = 1

            WHERE NULLIF(
                LTRIM(RTRIM(o.order_id)), ''
            ) IS NOT NULL
        )

        -- Keep one row per order and store it in a temporary table
        SELECT
            OrderID,
            OrderStatus,
            PaymentType,
            PaymentInstallments,
            PaymentCount
        INTO #OrderSource
        FROM OrderSource
        WHERE rn = 1;

        -- Update existing orders
        UPDATE d
        SET
            d.OrderStatus = s.OrderStatus,
            d.PaymentType = s.PaymentType,
            d.PaymentInstallments = s.PaymentInstallments,
            d.PaymentCount = s.PaymentCount

        FROM gold.DimOrderDetails d

        INNER JOIN #OrderSource s
            ON d.OrderID = s.OrderID;

        -- Insert new orders
        INSERT INTO gold.DimOrderDetails
        (
            OrderID,
            OrderStatus,
            PaymentType,
            PaymentInstallments,
            PaymentCount
        )
        SELECT
            s.OrderID,
            s.OrderStatus,
            s.PaymentType,
            s.PaymentInstallments,
            s.PaymentCount

        FROM #OrderSource s

        WHERE NOT EXISTS
        (
            SELECT 1
            FROM gold.DimOrderDetails d
            WHERE d.OrderID = s.OrderID
        );

        COMMIT TRANSACTION;

        -- Return loading results
        SELECT
            'DimOrderDetails' AS TableName,
            COUNT(*) AS TotalRows,
            COUNT(DISTINCT OrderID) AS UniqueOrders
        FROM gold.DimOrderDetails;

    END TRY

    BEGIN CATCH

        -- Roll back any open transaction and re-throw the error
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH
END;




-- Test 1: Run the procedure
EXEC gold.usp_LoadDimOrderDetails;

-- Test 2: Check order count and duplicates
SELECT
    COUNT(*) AS TotalOrders,
    COUNT(DISTINCT OrderID) AS UniqueOrders
FROM gold.DimOrderDetails;





-- Test 3: Inspect payment data
SELECT TOP 20
    OrderDetailsKey,
    OrderID,
    OrderStatus,
    PaymentType,
    PaymentInstallments,
    PaymentCount
FROM gold.DimOrderDetails
ORDER BY OrderDetailsKey;


-- Test 4: Check payment type distribution
SELECT
    PaymentType,
    COUNT(*) AS OrdersCount
FROM gold.DimOrderDetails
GROUP BY PaymentType
ORDER BY OrdersCount DESC;

-- Test 5: Rerun the procedure to confirm it is repeatable

EXEC gold.usp_LoadDimOrderDetails;

SELECT
    COUNT(*) AS TotalOrders,
    COUNT(DISTINCT OrderID) AS UniqueOrders
FROM gold.DimOrderDetails;


-- Test 6: Validate FactSales references to DimOrderDetails
SELECT
    COUNT(*) AS TotalSales,
    COUNT(d.OrderDetailsKey) AS MatchedOrders,
    COUNT(*) - COUNT(d.OrderDetailsKey) AS MissingReferences
FROM gold.FactSales f
LEFT JOIN gold.DimOrderDetails d
    ON f.OrderDetailsKey = d.OrderDetailsKey;







-- =========================================
-- gold.usp_LoadDimDate
-- Generates a calendar from the order date range and loads DimDate
-- =========================================

CREATE OR ALTER PROCEDURE gold.usp_LoadDimDate
AS
BEGIN
    SET NOCOUNT ON;
    -- Suppress row counts and roll back automatically on runtime errors
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Find the date range from source data
        DECLARE @StartDate DATE;
        DECLARE @EndDate DATE;

        SELECT
            @StartDate = MIN(CAST(order_purchase_timestamp AS DATE)),
            @EndDate = MAX(CAST(order_purchase_timestamp AS DATE))
        FROM stg.orders
        WHERE order_purchase_timestamp IS NOT NULL;

        -- Stop if no valid order dates exist
        IF @StartDate IS NULL OR @EndDate IS NULL
        BEGIN
            THROW 50010, 'No valid order dates found in stg.orders.', 1;
        END;

        -- Generate calendar dates
        ;WITH Calendar AS
        (
            SELECT @StartDate AS FullDate

            UNION ALL

            SELECT DATEADD(DAY, 1, FullDate)
            FROM Calendar
            WHERE FullDate < @EndDate
        )

        -- Build calendar attributes (DateKey format: YYYYMMDD)
        SELECT
            CONVERT(INT, CONVERT(CHAR(8), FullDate, 112)) AS DateKey,
            FullDate,
            DAY(FullDate) AS DayOfMonth,
            MONTH(FullDate) AS MonthNumber,

            DATENAME(MONTH, FullDate) AS MonthName,

            DATEPART(QUARTER, FullDate) AS Quarter,
            YEAR(FullDate) AS YearNumber,

            -- Monday = 1, Sunday = 7
            ((DATEDIFF(DAY, '19000101', FullDate) % 7) + 1)
                AS DayOfWeek,

            DATENAME(WEEKDAY, FullDate) AS DayName,

            DATEPART(ISO_WEEK, FullDate) AS WeekOfYear,

            -- Weekend flag (Saturday and Sunday)
            CASE
                WHEN ((DATEDIFF(DAY, '19000101', FullDate) % 7) + 1)
                     IN (6, 7)
                THEN 1
                ELSE 0
            END AS IsWeekend

        INTO #DateSource
        FROM Calendar
        OPTION (MAXRECURSION 0);

        -- Update existing dates
        UPDATE d
        SET
            d.DayOfMonth = s.DayOfMonth,
            d.MonthNumber = s.MonthNumber,
            d.MonthName = s.MonthName,
            d.Quarter = s.Quarter,
            d.YearNumber = s.YearNumber,
            d.DayOfWeek = s.DayOfWeek,
            d.DayName = s.DayName,
            d.WeekOfYear = s.WeekOfYear,
            d.IsWeekend = s.IsWeekend
        FROM gold.DimDate d
        INNER JOIN #DateSource s
            ON d.FullDate = s.FullDate;

        -- Insert missing dates
        INSERT INTO gold.DimDate
        (
            DateKey,
            FullDate,
            DayOfMonth,
            MonthNumber,
            MonthName,
            Quarter,
            YearNumber,
            DayOfWeek,
            DayName,
            WeekOfYear,
            IsWeekend
        )
        SELECT
            s.DateKey,
            s.FullDate,
            s.DayOfMonth,
            s.MonthNumber,
            s.MonthName,
            s.Quarter,
            s.YearNumber,
            s.DayOfWeek,
            s.DayName,
            s.WeekOfYear,
            s.IsWeekend
        FROM #DateSource s
        WHERE NOT EXISTS
        (
            SELECT 1
            FROM gold.DimDate d
            WHERE d.FullDate = s.FullDate
        );

        COMMIT TRANSACTION;

        -- Return loading results
        SELECT
            'DimDate' AS TableName,
            COUNT(*) AS TotalRows,
            MIN(FullDate) AS StartDate,
            MAX(FullDate) AS EndDate
        FROM gold.DimDate;

    END TRY
    BEGIN CATCH

        -- Roll back any open transaction and re-throw the error
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH
END;




-- Test 1: Run the procedure
EXEC gold.usp_LoadDimDate;


-- Test 2: Check date count and range
SELECT
    COUNT(*) AS TotalDates,
    COUNT(DISTINCT FullDate) AS UniqueDates,
    MIN(FullDate) AS StartDate,
    MAX(FullDate) AS EndDate
FROM gold.DimDate;



-- Test 3: Inspect DateKey values
SELECT TOP 10
    DateKey,
    FullDate,
    DayOfMonth,
    MonthNumber,
    MonthName,
    Quarter,
    YearNumber
FROM gold.DimDate
ORDER BY FullDate;

-- Test 4: Validate day-of-week attributes
SELECT TOP 15
    FullDate,
    DayOfWeek,
    DayName,
    IsWeekend
FROM gold.DimDate
ORDER BY FullDate;





-- Test 5: Rerun the procedure to confirm it is repeatable
EXEC gold.usp_LoadDimDate;

SELECT
    COUNT(*) AS TotalDates,
    COUNT(DISTINCT FullDate) AS UniqueDates
FROM gold.DimDate;



-- Test 6: Validate FactSales references to DimDate
SELECT
    COUNT(*) AS TotalSales,
    COUNT(d.DateKey) AS MatchedDates,
    COUNT(*) - COUNT(d.DateKey) AS MissingReferences
FROM gold.FactSales f
LEFT JOIN gold.DimDate d
    ON f.DateKey = d.DateKey;




-- =========================================
-- gold.usp_LoadFactSales
-- Incremental load of FactSales at order-item grain (update existing, insert new)
-- =========================================


CREATE OR ALTER PROCEDURE gold.usp_LoadFactSales
AS
BEGIN
    -- Suppress row counts and roll back automatically on runtime errors
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- =====================================
        -- 1. Count items in each order
        -- =====================================

        ;WITH ItemCounts AS
        (
            SELECT
                LOWER(LTRIM(RTRIM(order_id))) AS OrderID,
                COUNT(*) AS ItemsCount
            FROM stg.order_items
            GROUP BY LOWER(LTRIM(RTRIM(order_id)))
        ),

        -- =====================================
        -- 2. Get the latest valid review
        -- =====================================

        LatestReviews AS
        (
            SELECT
                LOWER(LTRIM(RTRIM(order_id))) AS OrderID,
                review_score,
                ROW_NUMBER() OVER
                (
                    PARTITION BY
                        LOWER(LTRIM(RTRIM(order_id)))
                    ORDER BY
                        review_creation_date DESC,
                        review_id DESC
                ) AS rn
            FROM stg.order_reviews
            WHERE review_score BETWEEN 1 AND 5
        )

        -- =====================================
        -- 3. Prepare FactSales source
        -- =====================================

        SELECT
            dc.CustomerKey,
            dp.ProductKey,
            ds.SellerKey,
            dod.OrderDetailsKey,
            dd.DateKey,

            oi.order_item_id AS OrderItemID,

            CAST(ic.ItemsCount AS TINYINT) AS ItemsInOrder,

            oi.price AS Price,
            oi.freight_value AS FreightValue,

            oi.price + oi.freight_value AS TotalSales,

            -- Days between purchase and delivery
            CASE
                WHEN o.order_delivered_customer_date IS NOT NULL
                THEN DATEDIFF
                (
                    DAY,
                    o.order_purchase_timestamp,
                    o.order_delivered_customer_date
                )
                ELSE NULL
            END AS DeliveryDays,

            -- Days between estimated and actual delivery (positive = late)
            CASE
                WHEN o.order_delivered_customer_date IS NOT NULL
                 AND o.order_estimated_delivery_date IS NOT NULL
                THEN DATEDIFF
                (
                    DAY,
                    o.order_estimated_delivery_date,
                    o.order_delivered_customer_date
                )
                ELSE NULL
            END AS DelayDays,

            -- Late delivery flag (1 = late, 0 = on time)
            CASE
                WHEN o.order_delivered_customer_date IS NULL
                  OR o.order_estimated_delivery_date IS NULL
                THEN NULL

                WHEN o.order_delivered_customer_date >
                     o.order_estimated_delivery_date
                THEN 1

                ELSE 0
            END AS IsLate,

            CAST(lr.review_score AS TINYINT) AS ReviewScore

        INTO #FactSource

        FROM stg.order_items oi

        INNER JOIN stg.orders o
            ON LOWER(LTRIM(RTRIM(oi.order_id))) =
               LOWER(LTRIM(RTRIM(o.order_id)))

        LEFT JOIN ItemCounts ic
            ON ic.OrderID =
               LOWER(LTRIM(RTRIM(oi.order_id)))

        LEFT JOIN LatestReviews lr
            ON lr.OrderID =
               LOWER(LTRIM(RTRIM(oi.order_id)))
               AND lr.rn = 1

        -- Resolve dimension surrogate keys
        LEFT JOIN gold.DimCustomer dc
            ON dc.CustomerID =
               LOWER(LTRIM(RTRIM(o.customer_id)))

        LEFT JOIN gold.DimProduct dp
            ON dp.ProductID =
               LOWER(LTRIM(RTRIM(oi.product_id)))

        LEFT JOIN gold.DimSeller ds
            ON ds.SellerID =
               LOWER(LTRIM(RTRIM(oi.seller_id)))

        LEFT JOIN gold.DimOrderDetails dod
            ON dod.OrderID =
               LOWER(LTRIM(RTRIM(oi.order_id)))

        LEFT JOIN gold.DimDate dd
            ON dd.FullDate =
               CAST(o.order_purchase_timestamp AS DATE);


        -- =====================================
        -- 4. Validate dimension references
        -- =====================================

        IF EXISTS
        (
            SELECT 1
            FROM #FactSource
            WHERE CustomerKey IS NULL
               OR ProductKey IS NULL
               OR SellerKey IS NULL
               OR OrderDetailsKey IS NULL
               OR DateKey IS NULL
               OR ItemsInOrder IS NULL
               OR Price IS NULL
               OR FreightValue IS NULL
        )
        BEGIN
            THROW 50020,
            'Missing dimension reference or required source value in FactSales.',
            1;
        END;


        -- =====================================
        -- 5. Validate fact grain
        -- =====================================

        IF EXISTS
        (
            SELECT 1
            FROM #FactSource
            GROUP BY OrderDetailsKey, OrderItemID
            HAVING COUNT(*) > 1
        )
        BEGIN
            THROW 50021,
            'Duplicate OrderDetailsKey and OrderItemID detected.',
            1;
        END;


        -- =====================================
        -- 6. Update existing fact records
        -- =====================================

        UPDATE f
        SET
            f.CustomerKey = s.CustomerKey,
            f.ProductKey = s.ProductKey,
            f.SellerKey = s.SellerKey,
            f.DateKey = s.DateKey,
            f.ItemsInOrder = s.ItemsInOrder,
            f.Price = s.Price,
            f.FreightValue = s.FreightValue,
            f.TotalSales = s.TotalSales,
            f.DeliveryDays = s.DeliveryDays,
            f.DelayDays = s.DelayDays,
            f.IsLate = s.IsLate,
            f.ReviewScore = s.ReviewScore

        FROM gold.FactSales f

        INNER JOIN #FactSource s
            ON f.OrderDetailsKey = s.OrderDetailsKey
           AND f.OrderItemID = s.OrderItemID;


        -- =====================================
        -- 7. Insert new fact records
        -- =====================================

        INSERT INTO gold.FactSales
        (
            CustomerKey,
            ProductKey,
            SellerKey,
            OrderDetailsKey,
            DateKey,
            OrderItemID,
            ItemsInOrder,
            Price,
            FreightValue,
            TotalSales,
            DeliveryDays,
            DelayDays,
            IsLate,
            ReviewScore
        )

        SELECT
            s.CustomerKey,
            s.ProductKey,
            s.SellerKey,
            s.OrderDetailsKey,
            s.DateKey,
            s.OrderItemID,
            s.ItemsInOrder,
            s.Price,
            s.FreightValue,
            s.TotalSales,
            s.DeliveryDays,
            s.DelayDays,
            s.IsLate,
            s.ReviewScore

        FROM #FactSource s

        WHERE NOT EXISTS
        (
            SELECT 1
            FROM gold.FactSales f
            WHERE f.OrderDetailsKey = s.OrderDetailsKey
              AND f.OrderItemID = s.OrderItemID
        );


        COMMIT TRANSACTION;


        -- =====================================
        -- 8. Return loading results
        -- =====================================

        SELECT
            'FactSales' AS TableName,
            COUNT(*) AS TotalRows,
            COUNT(DISTINCT SalesKey) AS UniqueSalesKeys,
            SUM(TotalSales) AS TotalSalesAmount
        FROM gold.FactSales;

    END TRY

    BEGIN CATCH

        -- Roll back any open transaction and re-throw the error
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH
END;


-- Test 1: Run the procedure (first load)
EXEC gold.usp_LoadFactSales;

-- Test 2: Check row count and duplicates
SELECT
    COUNT(*) AS TotalRows,
    COUNT(DISTINCT SalesKey) AS UniqueSalesKeys,
    COUNT(DISTINCT
        CONCAT(OrderDetailsKey, '-', OrderItemID)
    ) AS UniqueOrderItems
FROM gold.FactSales;


-- Test 3: Validate financial calculations
SELECT
    COUNT(*) AS TotalRows,

    SUM(Price) AS TotalProductPrice,

    SUM(FreightValue) AS TotalFreight,

    SUM(TotalSales) AS TotalSales,

    SUM(Price + FreightValue) AS ExpectedTotal

FROM gold.FactSales;





-- Test 4: Check delivery and review indicators

SELECT
    COUNT(*) AS TotalRows,

    SUM(CASE WHEN IsLate = 1 THEN 1 ELSE 0 END)
        AS LateOrdersItems,

    SUM(CASE WHEN IsLate = 0 THEN 1 ELSE 0 END)
        AS OnTimeOrdersItems,

    SUM(CASE WHEN ReviewScore IS NOT NULL THEN 1 ELSE 0 END)
        AS ReviewedItems,

    MIN(ReviewScore) AS MinReviewScore,

    MAX(ReviewScore) AS MaxReviewScore

FROM gold.FactSales;




-- Test 5: Validate all foreign key references
SELECT
    COUNT(*) AS TotalSales,

    SUM(CASE WHEN c.CustomerKey IS NULL THEN 1 ELSE 0 END)
        AS MissingCustomers,

    SUM(CASE WHEN p.ProductKey IS NULL THEN 1 ELSE 0 END)
        AS MissingProducts,

    SUM(CASE WHEN s.SellerKey IS NULL THEN 1 ELSE 0 END)
        AS MissingSellers,

    SUM(CASE WHEN o.OrderDetailsKey IS NULL THEN 1 ELSE 0 END)
        AS MissingOrders,

    SUM(CASE WHEN d.DateKey IS NULL THEN 1 ELSE 0 END)
        AS MissingDates

FROM gold.FactSales f

LEFT JOIN gold.DimCustomer c
    ON f.CustomerKey = c.CustomerKey

LEFT JOIN gold.DimProduct p
    ON f.ProductKey = p.ProductKey

LEFT JOIN gold.DimSeller s
    ON f.SellerKey = s.SellerKey

LEFT JOIN gold.DimOrderDetails o
    ON f.OrderDetailsKey = o.OrderDetailsKey

LEFT JOIN gold.DimDate d
    ON f.DateKey = d.DateKey;


-- =========================================
-- gold.usp_LoadDimCustomer
-- Incremental load of DimCustomer from stg.customers (update existing, insert new)
-- =========================================

CREATE OR ALTER PROCEDURE gold.usp_LoadDimCustomer
AS
BEGIN
    -- Suppress row counts and roll back automatically on runtime errors
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Prepare customer source data
        SELECT
            CustomerID,
            CustomerUniqueID,
            ZipCodePrefix,
            City,
            State,
            Latitude,
            Longitude
        INTO #CustomerSource
        FROM
        (
            SELECT
                LOWER(LTRIM(RTRIM(c.customer_id))) AS CustomerID,
                LOWER(LTRIM(RTRIM(c.customer_unique_id))) AS CustomerUniqueID,

                -- Standardize zip code to 5 digits
                RIGHT(
                    '00000' +
                    LTRIM(RTRIM(c.customer_zip_code_prefix)),
                    5
                ) AS ZipCodePrefix,

                NULLIF(
                    LOWER(LTRIM(RTRIM(c.customer_city))),
                    ''
                ) AS City,

                UPPER(LTRIM(RTRIM(c.customer_state))) AS State,

                g.lat AS Latitude,
                g.lng AS Longitude,

                -- Keep one row per CustomerID
                ROW_NUMBER() OVER
                (
                    PARTITION BY
                        LOWER(LTRIM(RTRIM(c.customer_id)))
                    ORDER BY c.customer_id
                ) AS rn

            FROM stg.customers c

            -- Add geolocation by zip prefix
            LEFT JOIN stg.geo_zip g
                ON g.zip_prefix =
                    RIGHT(
                        '00000' +
                        LTRIM(RTRIM(c.customer_zip_code_prefix)),
                        5
                    )

            -- Exclude records with missing keys
            WHERE NULLIF(
                LTRIM(RTRIM(c.customer_id)), ''
            ) IS NOT NULL

            AND NULLIF(
                LTRIM(RTRIM(c.customer_unique_id)), ''
            ) IS NOT NULL

        ) AS SourceData
        WHERE rn = 1;

        -- Update existing customers
        UPDATE d
        SET
            d.CustomerUniqueID = s.CustomerUniqueID,
            d.ZipCodePrefix = s.ZipCodePrefix,
            d.City = s.City,
            d.State = s.State,
            d.Latitude = s.Latitude,
            d.Longitude = s.Longitude

        FROM gold.DimCustomer d
        INNER JOIN #CustomerSource s
            ON d.CustomerID = s.CustomerID;

        -- Insert new customers
        INSERT INTO gold.DimCustomer
        (
            CustomerID,
            CustomerUniqueID,
            ZipCodePrefix,
            City,
            State,
            Latitude,
            Longitude
        )
        SELECT
            s.CustomerID,
            s.CustomerUniqueID,
            s.ZipCodePrefix,
            s.City,
            s.State,
            s.Latitude,
            s.Longitude

        FROM #CustomerSource s

        WHERE NOT EXISTS
        (
            SELECT 1
            FROM gold.DimCustomer d
            WHERE d.CustomerID = s.CustomerID
        );

        COMMIT TRANSACTION;

        -- Return loading results
        SELECT
            'DimCustomer' AS TableName,
            COUNT(*) AS TotalRows,
            COUNT(DISTINCT CustomerID) AS UniqueCustomers
        FROM gold.DimCustomer;

    END TRY
    BEGIN CATCH

        -- Roll back any open transaction and re-throw the error
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH
END;


-- Test 1: Run the procedure and check customer count
EXEC gold.usp_LoadDimCustomer;

SELECT
    COUNT(*) AS TotalCustomers,
    COUNT(DISTINCT CustomerID) AS UniqueCustomers
FROM gold.DimCustomer;




-- Test 2: Validate FactSales references to DimCustomer
SELECT
    COUNT(*) AS TotalSales,
    COUNT(d.CustomerKey) AS MatchedCustomers
FROM gold.FactSales f
LEFT JOIN gold.DimCustomer d
    ON f.CustomerKey = d.CustomerKey;












-- =========================================
-- gold.usp_LoadDimCustomer
-- Re-created definition (same logic as the incremental version above)
-- =========================================
CREATE OR ALTER PROCEDURE gold.usp_LoadDimCustomer
AS
BEGIN
    -- Suppress row counts and roll back automatically on runtime errors
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Prepare customer source data
        SELECT
            CustomerID,
            CustomerUniqueID,
            ZipCodePrefix,
            City,
            State,
            Latitude,
            Longitude
        INTO #CustomerSource
        FROM
        (
            SELECT
                LOWER(LTRIM(RTRIM(c.customer_id))) AS CustomerID,
                LOWER(LTRIM(RTRIM(c.customer_unique_id))) AS CustomerUniqueID,

                -- Standardize zip code to 5 digits
                RIGHT(
                    '00000' +
                    LTRIM(RTRIM(c.customer_zip_code_prefix)),
                    5
                ) AS ZipCodePrefix,

                NULLIF(
                    LOWER(LTRIM(RTRIM(c.customer_city))),
                    ''
                ) AS City,

                UPPER(LTRIM(RTRIM(c.customer_state))) AS State,

                g.lat AS Latitude,
                g.lng AS Longitude,

                -- Keep one row per CustomerID
                ROW_NUMBER() OVER
                (
                    PARTITION BY
                        LOWER(LTRIM(RTRIM(c.customer_id)))
                    ORDER BY c.customer_id
                ) AS rn

            FROM stg.customers c

            -- Add geolocation by zip prefix
            LEFT JOIN stg.geo_zip g
                ON g.zip_prefix =
                    RIGHT(
                        '00000' +
                        LTRIM(RTRIM(c.customer_zip_code_prefix)),
                        5
                    )

            -- Exclude records with missing keys
            WHERE NULLIF(
                LTRIM(RTRIM(c.customer_id)), ''
            ) IS NOT NULL

            AND NULLIF(
                LTRIM(RTRIM(c.customer_unique_id)), ''
            ) IS NOT NULL

        ) AS SourceData
        WHERE rn = 1;

        -- Update existing customers
        UPDATE d
        SET
            d.CustomerUniqueID = s.CustomerUniqueID,
            d.ZipCodePrefix = s.ZipCodePrefix,
            d.City = s.City,
            d.State = s.State,
            d.Latitude = s.Latitude,
            d.Longitude = s.Longitude

        FROM gold.DimCustomer d
        INNER JOIN #CustomerSource s
            ON d.CustomerID = s.CustomerID;

        -- Insert new customers
        INSERT INTO gold.DimCustomer
        (
            CustomerID,
            CustomerUniqueID,
            ZipCodePrefix,
            City,
            State,
            Latitude,
            Longitude
        )
        SELECT
            s.CustomerID,
            s.CustomerUniqueID,
            s.ZipCodePrefix,
            s.City,
            s.State,
            s.Latitude,
            s.Longitude

        FROM #CustomerSource s

        WHERE NOT EXISTS
        (
            SELECT 1
            FROM gold.DimCustomer d
            WHERE d.CustomerID = s.CustomerID
        );

        COMMIT TRANSACTION;

        -- Return loading results
        SELECT
            'DimCustomer' AS TableName,
            COUNT(*) AS TotalRows,
            COUNT(DISTINCT CustomerID) AS UniqueCustomers
        FROM gold.DimCustomer;

    END TRY
    BEGIN CATCH

        -- Roll back any open transaction and re-throw the error
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH
END;



-- Test 1: Run the procedure and check customer count
EXEC gold.usp_LoadDimCustomer;

SELECT
    COUNT(*) AS TotalCustomers,
    COUNT(DISTINCT CustomerID) AS UniqueCustomers
FROM gold.DimCustomer;


-- Test 2: Validate FactSales references to DimCustomer
SELECT
    COUNT(*) AS TotalSales,
    COUNT(d.CustomerKey) AS MatchedCustomers
FROM gold.FactSales f
LEFT JOIN gold.DimCustomer d
    ON f.CustomerKey = d.CustomerKey;


-- =========================================
-- gold.usp_LoadWarehouse
-- Master procedure: loads all dimensions first, then the fact table
-- =========================================


CREATE OR ALTER PROCEDURE gold.usp_LoadWarehouse
AS
BEGIN
    -- Suppress row counts and roll back automatically on runtime errors
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY

        -- Log load start
        PRINT '================================';
        PRINT 'Starting Gold Data Warehouse Load';
        PRINT '================================';

        -- Step 1: Load Customer Dimension
        PRINT 'Step 1: Loading DimCustomer...';
        EXEC gold.usp_LoadDimCustomer;

        -- Step 2: Load Product Dimension
        PRINT 'Step 2: Loading DimProduct...';
        EXEC gold.usp_LoadDimProduct;

        -- Step 3: Load Seller Dimension
        PRINT 'Step 3: Loading DimSeller...';
        EXEC gold.usp_LoadDimSeller;

        -- Step 4: Load Order Details Dimension
        PRINT 'Step 4: Loading DimOrderDetails...';
        EXEC gold.usp_LoadDimOrderDetails;

        -- Step 5: Load Date Dimension
        PRINT 'Step 5: Loading DimDate...';
        EXEC gold.usp_LoadDimDate;

        -- Step 6: Load Fact Table
        PRINT 'Step 6: Loading FactSales...';
        EXEC gold.usp_LoadFactSales;

        -- Log successful completion
        PRINT '================================';
        PRINT 'Gold Data Warehouse Load Completed';
        PRINT '================================';

        -- Final loading summary
        SELECT 'DimCustomer' AS TableName,
               COUNT(*) AS TotalRows
        FROM gold.DimCustomer

        UNION ALL

        SELECT 'DimProduct',
               COUNT(*)
        FROM gold.DimProduct

        UNION ALL

        SELECT 'DimSeller',
               COUNT(*)
        FROM gold.DimSeller

        UNION ALL

        SELECT 'DimOrderDetails',
               COUNT(*)
        FROM gold.DimOrderDetails

        UNION ALL

        SELECT 'DimDate',
               COUNT(*)
        FROM gold.DimDate

        UNION ALL

        SELECT 'FactSales',
               COUNT(*)
        FROM gold.FactSales;

    END TRY

    BEGIN CATCH

        -- Log the failure and re-throw the error
        PRINT 'Gold Data Warehouse Load Failed';

        THROW;

    END CATCH
END;



-- Test 1: Verify the procedure exists
SELECT
    ROUTINE_SCHEMA,
    ROUTINE_NAME,
    ROUTINE_TYPE
FROM INFORMATION_SCHEMA.ROUTINES
WHERE ROUTINE_SCHEMA = 'gold'
  AND ROUTINE_NAME = 'usp_LoadWarehouse';



-- Test 2: Run the full warehouse load
  EXEC gold.usp_LoadWarehouse;




-- Test 3: Verify row counts for all tables

SELECT 'DimCustomer' AS TableName, COUNT(*) AS TotalRows
FROM gold.DimCustomer
UNION ALL
SELECT 'DimProduct', COUNT(*) FROM gold.DimProduct
UNION ALL
SELECT 'DimSeller', COUNT(*) FROM gold.DimSeller
UNION ALL
SELECT 'DimOrderDetails', COUNT(*) FROM gold.DimOrderDetails
UNION ALL
SELECT 'DimDate', COUNT(*) FROM gold.DimDate
UNION ALL
SELECT 'FactSales', COUNT(*) FROM gold.FactSales;



-- Post-load validation: verify row counts in Azure SQL
SELECT 'DimCustomer' AS TableName,
       COUNT(*) AS TotalRows
FROM gold.DimCustomer

UNION ALL

SELECT 'DimProduct', COUNT(*)
FROM gold.DimProduct

UNION ALL

SELECT 'DimSeller', COUNT(*)
FROM gold.DimSeller

UNION ALL

SELECT 'DimOrderDetails', COUNT(*)
FROM gold.DimOrderDetails

UNION ALL

SELECT 'DimDate', COUNT(*)
FROM gold.DimDate

UNION ALL

SELECT 'FactSales', COUNT(*)
FROM gold.FactSales;


-- Inspect the master procedure definition before rerunning

SELECT OBJECT_DEFINITION(
    OBJECT_ID('gold.usp_LoadWarehouse')
) AS ProcedureDefinition;


-- Extract the definitions of the six load procedures
SELECT
    SCHEMA_NAME(o.schema_id) AS SchemaName,
    o.name AS ProcedureName,
    m.definition AS ProcedureDefinition
FROM sys.procedures o
INNER JOIN sys.sql_modules m
    ON o.object_id = m.object_id
WHERE o.object_id IN
(
    OBJECT_ID('gold.usp_LoadDimCustomer'),
    OBJECT_ID('gold.usp_LoadDimProduct'),
    OBJECT_ID('gold.usp_LoadDimSeller'),
    OBJECT_ID('gold.usp_LoadDimOrderDetails'),
    OBJECT_ID('gold.usp_LoadDimDate'),
    OBJECT_ID('gold.usp_LoadFactSales')
)
ORDER BY o.name;


-- Inspect unique constraints and indexes on Gold tables
SELECT
    t.name AS TableName,
    i.name AS IndexName,
    i.is_unique AS IsUnique,
    i.is_primary_key AS IsPrimaryKey,
    STRING_AGG(c.name, ', ') AS IndexedColumns
FROM sys.tables t
INNER JOIN sys.schemas s
    ON t.schema_id = s.schema_id
INNER JOIN sys.indexes i
    ON t.object_id = i.object_id
INNER JOIN sys.index_columns ic
    ON i.object_id = ic.object_id
    AND i.index_id = ic.index_id
INNER JOIN sys.columns c
    ON ic.object_id = c.object_id
    AND ic.column_id = c.column_id
WHERE s.name = 'gold'
  AND t.name IN
  (
      'DimCustomer',
      'DimProduct',
      'DimSeller',
      'DimOrderDetails',
      'DimDate',
      'FactSales'
  )
  AND i.is_hypothetical = 0
  AND ic.key_ordinal > 0
GROUP BY
    t.name,
    i.name,
    i.is_unique,
    i.is_primary_key
ORDER BY t.name, i.name;





-- Check current duplicate counts per table
SELECT
    'DimCustomer' AS TableName,
    COUNT(*) - COUNT(DISTINCT CustomerID) AS DuplicateRows
FROM gold.DimCustomer

UNION ALL

SELECT
    'DimProduct',
    COUNT(*) - COUNT(DISTINCT ProductID)
FROM gold.DimProduct

UNION ALL

SELECT
    'DimSeller',
    COUNT(*) - COUNT(DISTINCT SellerID)
FROM gold.DimSeller

UNION ALL



SELECT
    'DimOrderDetails',
    COUNT(*) - COUNT(DISTINCT OrderID)
FROM gold.DimOrderDetails

UNION ALL

SELECT
    'DimDate',
    COUNT(*) - COUNT(DISTINCT FullDate)
FROM gold.DimDate

UNION ALL

SELECT
    'FactSales',
    COUNT(*) - COUNT(*)
FROM
(
    SELECT OrderDetailsKey, OrderItemID
    FROM gold.FactSales
    GROUP BY OrderDetailsKey, OrderItemID
) AS F;


-- Calculate actual duplicate rows in FactSales
SELECT
    'FactSales' AS TableName,
    (SELECT COUNT(*) FROM gold.FactSales)
    -
    (
        SELECT COUNT(*)
        FROM
        (
            SELECT OrderDetailsKey, OrderItemID
            FROM gold.FactSales
            GROUP BY OrderDetailsKey, OrderItemID
        ) AS F
    ) AS DuplicateRows;



-- Record current row counts (before rerun)

SELECT
    'DimCustomer' AS TableName,
    COUNT(*) AS TotalRows
FROM gold.DimCustomer

UNION ALL
SELECT 'DimProduct', COUNT(*)
FROM gold.DimProduct

UNION ALL
SELECT 'DimSeller', COUNT(*)
FROM gold.DimSeller

UNION ALL
SELECT 'DimOrderDetails', COUNT(*)
FROM gold.DimOrderDetails

UNION ALL
SELECT 'DimDate', COUNT(*)
FROM gold.DimDate

UNION ALL
SELECT 'FactSales', COUNT(*)
FROM gold.FactSales;

-- Total Sales
SELECT
    COUNT(*) AS TotalTransactions,
    SUM(TotalSales) AS TotalSalesAmount,
    SUM(Price) AS TotalProductPrice,
    SUM(FreightValue) AS TotalFreight
FROM gold.FactSales;





-- Row counts: Customer, Product, Seller, and FactSales


SELECT
    'DimCustomer' AS TableName,
    COUNT(*) AS TotalRows
FROM gold.DimCustomer

UNION ALL

SELECT 'DimProduct', COUNT(*)
FROM gold.DimProduct

UNION ALL

SELECT 'DimSeller', COUNT(*)
FROM gold.DimSeller

UNION ALL

SELECT 'FactSales', COUNT(*)
FROM gold.FactSales;


-- Row counts for all Gold tables

SELECT 'DimCustomer' AS TableName, COUNT(*) AS TotalRows
FROM gold.DimCustomer

UNION ALL

SELECT 'DimProduct', COUNT(*)
FROM gold.DimProduct

UNION ALL

SELECT 'DimSeller', COUNT(*)
FROM gold.DimSeller

UNION ALL

SELECT 'DimOrderDetails', COUNT(*)
FROM gold.DimOrderDetails

UNION ALL

SELECT 'DimDate', COUNT(*)
FROM gold.DimDate

UNION ALL

SELECT 'FactSales', COUNT(*)
FROM gold.FactSales;





-- Duplicate checks per table
SELECT
    'DimCustomer' AS TableName,
    COUNT(*) - COUNT(DISTINCT CustomerID) AS DuplicateRows
FROM gold.DimCustomer

UNION ALL

SELECT
    'DimProduct',
    COUNT(*) - COUNT(DISTINCT ProductID)
FROM gold.DimProduct

UNION ALL

SELECT
    'DimSeller',
    COUNT(*) - COUNT(DISTINCT SellerID)
FROM gold.DimSeller

UNION ALL

SELECT
    'DimOrderDetails',
    COUNT(*) - COUNT(DISTINCT OrderID)
FROM gold.DimOrderDetails

UNION ALL

SELECT
    'DimDate',
    COUNT(*) - COUNT(DISTINCT FullDate)
FROM gold.DimDate

UNION ALL

SELECT
    'FactSales',
    COUNT(*) - COUNT(*)
FROM
(
    SELECT OrderDetailsKey, OrderItemID
    FROM gold.FactSales
    GROUP BY OrderDetailsKey, OrderItemID
) AS F;