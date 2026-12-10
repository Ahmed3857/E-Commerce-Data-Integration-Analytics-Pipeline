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
