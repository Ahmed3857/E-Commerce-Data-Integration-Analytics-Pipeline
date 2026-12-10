<!--
╔══════════════════════════════════════════════════════════════════════╗
║  HOW TO ADD IMAGES                                                   ║
║  1. Create a folder named "images" in the repository root.           ║
║  2. Search this file for:  IMAGE_PLACEHOLDER                         ║
║  3. Replace each placeholder block with the ready-made line shown    ║
║     in the HTML comment right above it.                              ║
╚══════════════════════════════════════════════════════════════════════╝
-->

<!-- 🖼️ IMAGE_PLACEHOLDER_1 — Project banner / logo (optional)
     Replace the block below with:
     <p align="center"><img src="images/banner.png" alt="Olist Data Engineering Banner" width="100%"></p>
-->
> 🖼️ **[IMAGE_PLACEHOLDER_1]** — *Project banner or logo (optional)*

<h1 align="center">Olist E-Commerce Data Engineering Project</h1>

<p align="center">
  <b>End-to-End Cloud Data Engineering Solution</b><br>
  Azure · Data Factory · PySpark · SQL Server · Power BI
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Cloud-Microsoft%20Azure-0078D4?logo=microsoftazure&logoColor=white" alt="Azure">
  <img src="https://img.shields.io/badge/Orchestration-Azure%20Data%20Factory-0062AD?logo=azuredatafactory&logoColor=white" alt="ADF">
  <img src="https://img.shields.io/badge/Processing-Apache%20PySpark-E25A1C?logo=apachespark&logoColor=white" alt="PySpark">
  <img src="https://img.shields.io/badge/Language-Python-3776AB?logo=python&logoColor=white" alt="Python">
  <img src="https://img.shields.io/badge/Database-Azure%20SQL%20%7C%20T--SQL-CC2927?logo=microsoftsqlserver&logoColor=white" alt="SQL">
  <img src="https://img.shields.io/badge/BI-Power%20BI-F2C811?logo=powerbi&logoColor=black" alt="Power BI">
  <img src="https://img.shields.io/badge/Architecture-Medallion-8A2BE2" alt="Medallion">
</p>

---

## Table of Contents

1. [Project Overview](#1-project-overview)
2. [Project Objectives](#2-project-objectives)
3. [System Architecture](#3-system-architecture)
4. [Medallion Architecture](#4-medallion-architecture)
5. [Data Warehouse Design](#5-data-warehouse-design)
6. [Data Warehouse Statistics](#6-data-warehouse-statistics)
7. [Automation & Orchestration](#7-automation--orchestration)
8. [Testing & Data Validation](#8-testing--data-validation)
9. [Power BI Dashboard](#9-power-bi-dashboard)
10. [Technologies & Tools](#10-technologies--tools)
11. [Project Challenges & Learning Outcomes](#11-project-challenges--learning-outcomes)
12. [Project Team](#12-project-team)
13. [Project Deliverables](#13-project-deliverables)
14. [Conclusion](#14-conclusion)

---

## 1. Project Overview

This project is an **end-to-end Data Engineering solution** built on the Brazilian **Olist E-Commerce** dataset.

The main objective is to design and implement a cloud-based data pipeline that:

- Ingests raw data
- Performs data cleaning and transformation
- Loads structured data into a **dimensional Data Warehouse**
- Delivers business insights through an **interactive Power BI dashboard**

The solution follows the **Medallion Architecture** (Bronze → Silver → Gold) and leverages **Microsoft Azure** services, **Apache PySpark**, **Python**, and **T-SQL**. It also includes **automated Data Warehouse loading** through Azure Data Factory with a **daily scheduled trigger**.

<!-- 🖼️ IMAGE_PLACEHOLDER_2 — Project infographic (optional)
     Replace the block below with:
     ![Project Infographic](images/infographic.png)
-->
> 🖼️ **[IMAGE_PLACEHOLDER_2]** — *Project infographic (optional)*

---

## 2. Project Objectives

- [x] Build an end-to-end Data Engineering pipeline
- [x] Ingest raw CSV files using **Azure Data Factory**
- [x] Store raw and processed data in **Azure Data Lake Storage Gen2**
- [x] Perform data cleaning and transformation using **Python** and **PySpark**
- [x] Implement a **SQL Staging Layer**
- [x] Design and implement a **dimensional Data Warehouse**
- [x] Build a **Star Schema** using Dimension and Fact tables
- [x] Automate Gold layer loading using **T-SQL Stored Procedures**
- [x] Schedule daily pipeline execution using **Azure Data Factory**
- [x] Develop an interactive **Power BI dashboard**

---

## 3. System Architecture

### End-to-End Data Flow

```mermaid
flowchart TD
    A[("Olist CSV Dataset<br/>(Source)")] --> B["Azure Data Factory<br/>Copy Activity"]
    B --> C[("ADLS Gen2<br/>Bronze")]
    C --> D["Google Colab<br/>Apache PySpark"]
    D --> E[("ADLS Gen2<br/>Silver")]
    E --> F["Azure Data Factory<br/>Copy Activity"]
    F --> G[("Azure SQL<br/>Staging Tables")]
    G --> H["Azure Data Factory<br/>Gold Loading Pipeline"]
    H --> I["Main T-SQL<br/>Stored Procedure"]
    I --> J[("Azure SQL<br/>Gold Data Warehouse")]
    J --> K["Power BI Dashboard"]
```

<!-- 🖼️ IMAGE_PLACEHOLDER_3 — Full architecture diagram
     Replace the block below with:
     ![System Architecture](images/architecture.png)
-->
> 🖼️ **[IMAGE_PLACEHOLDER_3]** — *End-to-end system architecture diagram*

### Automated Gold Loading Workflow

A dedicated Azure Data Factory pipeline loads data from the **SQL Staging Tables** into the **Gold Data Warehouse**. The pipeline is connected to the **main T-SQL Stored Procedure**, which executes the required warehouse loading operations.

A **daily Schedule Trigger** starts this pipeline automatically at **2:00 AM** every day.

```mermaid
flowchart LR
    T["Daily Schedule Trigger<br/>02:00 AM"] --> P["Azure Data Factory<br/>Pipeline"]
    P --> S["Main Stored<br/>Procedure"]
    S --> ST[("SQL Staging<br/>Tables")]
    ST --> G[("Gold Dimensions<br/>& Fact Tables")]
```

---

## 4. Medallion Architecture

| Layer | Technology | Purpose |
|:------|:-----------|:--------|
| 🥉 **Bronze** | Azure Data Factory + ADLS Gen2 | Raw data ingestion |
| 🥈 **Silver** | Python + PySpark + Google Colab | Data cleaning & standardization |
| 🥇 **Gold** | Azure SQL Database + T-SQL | Business-ready dimensional model |

### 🥉 Bronze Layer — Raw Data

**Technology:** Azure Data Factory + Azure Data Lake Storage Gen2

- Ingests the original Olist CSV files
- Uses **ADF Copy Activity** to transfer source data
- Stores raw data in the Bronze layer
- Preserves the original source data

### 🥈 Silver Layer — Cleaned Data

**Technology:** Python + Apache PySpark + Google Colab

- Performs data profiling and inspection
- Handles duplicate records
- Processes missing and invalid values
- Standardizes data types and date formats
- Applies data quality checks
- Stores cleaned datasets in **ADLS Gen2 Silver**

### 🥇 Gold Layer — Business-Ready Data

**Technology:** Azure SQL Database + T-SQL

- Receives Silver data through Azure Data Factory
- Loads data into SQL Staging Tables
- Uses **T-SQL Stored Procedures** for transformation and loading
- Implements dimensional modeling
- Provides structured analytical data through a **Star Schema**

<!-- 🖼️ IMAGE_PLACEHOLDER_4 — Medallion Architecture / ADLS containers
     Replace the block below with:
     ![Medallion Architecture](images/medallion.png)
-->
> 🖼️ **[IMAGE_PLACEHOLDER_4]** — *Medallion Architecture diagram or ADLS Gen2 containers screenshot*

---

## 5. Data Warehouse Design

The Gold layer is modeled as a **Star Schema** consisting of five dimension tables and one fact table.

```mermaid
flowchart LR
    DC[DimCustomer] --> F{{FactSales}}
    DP[DimProduct] --> F
    DS[DimSeller] --> F
    DO[DimOrderDetails] --> F
    DD[DimDate] --> F
```

### Dimension Tables

| Table | Description |
|:------|:------------|
| `DimCustomer` | Customer information |
| `DimProduct` | Product information |
| `DimSeller` | Seller information |
| `DimOrderDetails` | Order-related information |
| `DimDate` | Date dimension |

### Fact Table

| Table | Description |
|:------|:------------|
| `FactSales` | Transaction-level sales data |

The Data Warehouse uses **surrogate keys** and **relational relationships** to support analytical queries and reporting.

<!-- 🖼️ IMAGE_PLACEHOLDER_5 — Star Schema / ERD (e.g., SSMS Database Diagram)
     Replace the block below with:
     ![Star Schema](images/star_schema.png)
-->
> 🖼️ **[IMAGE_PLACEHOLDER_5]** — *Star Schema / ERD diagram*

---

## 6. Data Warehouse Statistics

Validated row counts of the Gold tables:

| Gold Table | Total Rows |
|:-----------|-----------:|
| `DimCustomer` | 99,441 |
| `DimProduct` | 32,951 |
| `DimSeller` | 3,095 |
| `DimOrderDetails` | 99,441 |
| `DimDate` | 1,096 |
| `FactSales` | 112,650 |

---

## 7. Automation & Orchestration

Azure Data Factory is used for both **data ingestion** and **orchestration**. The Gold loading process is automated through a dedicated ADF pipeline connected to the main T-SQL Stored Procedure.

### Automation Features

- ✅ ADF Copy Activities for data movement
- ✅ Dedicated Gold Loading Pipeline
- ✅ Main Stored Procedure for warehouse loading
- ✅ Daily Schedule Trigger
- ✅ Scheduled execution at **2:00 AM**
- ✅ Pipeline execution monitoring

<!-- 🖼️ IMAGE_PLACEHOLDER_6 — ADF pipeline canvas screenshot
     Replace the block below with:
     ![ADF Gold Loading Pipeline](images/adf_pipeline.png)
-->
> 🖼️ **[IMAGE_PLACEHOLDER_6]** — *Azure Data Factory Gold Loading Pipeline screenshot*

<!-- 🖼️ IMAGE_PLACEHOLDER_7 — Schedule trigger / pipeline monitoring screenshot
     Replace the block below with:
     ![ADF Trigger & Monitoring](images/adf_trigger_monitor.png)
-->
> 🖼️ **[IMAGE_PLACEHOLDER_7]** — *Schedule Trigger (02:00 AM) and pipeline run monitoring screenshot*

---

## 8. Testing & Data Validation

The project underwent several validation tests:

| Test | Purpose | Status |
|:-----|:--------|:------:|
| Gold Tables Validation | Verify expected row counts | ✅ Passed |
| Referential Integrity | Validate relationships between Fact and Dimension tables | ✅ Passed |
| NULL Validation | Check missing key values | ✅ Passed |
| Invalid Values Validation | Detect invalid prices, quantities, and freight values | ✅ Passed |
| Sales Reconciliation | Compare Silver and Gold financial totals | ✅ Passed |
| Pipeline Re-run Testing | Verify safe pipeline re-execution | ✅ Passed |
| Power BI Validation | Verify dashboard refresh and displayed results | ✅ Passed |

> **All performed validation checkpoints were successfully passed.**

---

## 9. Power BI Dashboard

An interactive Power BI dashboard was developed to transform the Gold Data Warehouse into meaningful business insights.

### Dashboard Screenshots

<!-- 🖼️ IMAGE_PLACEHOLDER_8 — Dashboard main page
     Replace the block below with:
     ![Dashboard - Overview](images/dashboard_overview.png)
-->
> 🖼️ **[IMAGE_PLACEHOLDER_8]** — *Power BI dashboard — main page*

<!-- 🖼️ IMAGE_PLACEHOLDER_9 — Dashboard additional page
     Replace the block below with:
     ![Dashboard - Page 2](images/dashboard_page2.png)
-->
> 🖼️ **[IMAGE_PLACEHOLDER_9]** — *Power BI dashboard — additional page (duplicate this block for more pages)*

---

## 10. Technologies & Tools

| Technology | Purpose |
|:-----------|:--------|
| **Microsoft Azure** | Cloud infrastructure |
| **Azure Data Lake Storage Gen2** | Data storage |
| **Azure Data Factory** | Data ingestion and orchestration |
| **Azure Schedule Trigger** | Daily automation |
| **Google Colab** | PySpark development environment |
| **Python** | Data processing |
| **Apache PySpark** | Data cleaning and transformation |
| **Azure SQL Database** | Staging and Data Warehouse |
| **T-SQL** | Transformations and Stored Procedures |
| **Power BI** | Business Intelligence and visualization |
| **Git & GitHub** | Version control and collaboration |

---

## 11. Project Challenges & Learning Outcomes

Throughout the project, the team worked on:

- Designing a cloud-based Data Engineering architecture
- Handling real-world data quality issues
- Implementing the Medallion Architecture
- Working with distributed data processing using PySpark
- Building a dimensional Data Warehouse
- Implementing automated SQL data loading
- Orchestrating scheduled workflows using Azure Data Factory
- Validating data accuracy and pipeline reliability
- Building an interactive Business Intelligence solution

---

## 12. Project Team

| Name | Role |
|:-----|:-----|
| **Hamza Sherif Hamdi Ahmed** | 👑 Team Leader |
| Ahmed Abdelhamid Abdelrazek Hafez | Team Member |
| Abdelrahman Ali Mohamed Abdelhady | Team Member |
| Mohamed Mahmoud Mohamed Abdelhakim | Team Member |
| Mohamed Ehab Mohamed Abdel Fattah | Team Member |

---

## 13. Project Deliverables

- [x] End-to-End Data Engineering Pipeline
- [x] Azure Data Lake Bronze and Silver Layers
- [x] PySpark Data Cleaning and Transformation
- [x] SQL Staging Layer
- [x] Gold Dimensional Data Warehouse
- [x] Star Schema
- [x] T-SQL Stored Procedures
- [x] Automated Azure Data Factory Pipeline
- [x] Daily Scheduled Execution
- [x] Interactive Power BI Dashboard
- [x] Technical Documentation
- [x] Project Infographic
- [x] Final Presentation and Demo

---

## 14. Conclusion

This project demonstrates the implementation of a complete **cloud-based Data Engineering workflow**, covering data ingestion, data processing, data quality, dimensional modeling, Data Warehouse automation, and Business Intelligence.

By integrating **Microsoft Azure**, **Apache PySpark**, **T-SQL**, and **Power BI**, the solution provides a structured and automated approach to transforming raw e-commerce data into business-ready analytical information.

---

<p align="center">
  ⭐ If you found this project useful, consider giving it a star!
</p>
