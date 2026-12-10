-- Main Procedure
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
