# Customer Sales Data Cleaning and ETL Pipeline

## Project Overview
This mock freelance project demonstrates a basic Data Engineering workflow:
Extract raw sales data, transform and clean it with Python, and prepare it for loading into a SQL database.

## Tools
- Python
- Pandas
- SQL
- CSV
- MySQL / PostgreSQL

## ETL Steps
1. Extract: Read the raw CSV file.
2. Transform:
   - Remove duplicate records.
   - Handle missing customer names.
   - Standardize city names.
   - Convert dates and numeric columns.
   - Calculate Total_Amount.
3. Load: Save the cleaned dataset and provide a SQL schema for database loading.

## Final Results
- Raw records: 22
- Clean records: 21
- Duplicate records removed: 1
- Missing customer names handled: 1
- Total orders: 21
- Total units sold: 69
- Total sales: $9,515.00
- Average order value: $453.10
- Top product by revenue: Laptop ($5,600.00)
- Top city by revenue: Cairo ($6,355.00)

## How to Run
1. Install Python and Pandas:
   pip install pandas
2. Put `raw_sales_data.csv` and `etl_pipeline.py` in the same folder.
3. Run:
   python etl_pipeline.py
4. The script creates `cleaned_sales_data.csv`.
5. Use `sales_analysis.sql` to create the SQL table and run analytical queries.

## Freelance Use Case
The project represents a service that can be offered to clients who need raw operational data cleaned, transformed, and prepared for analytics.
