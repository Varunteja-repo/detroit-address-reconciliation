-- Step 0: warehouse, database, schemas, file format and stage.
-- Run once in a Snowsight SQL worksheet.

USE ROLE SYSADMIN;

CREATE WAREHOUSE IF NOT EXISTS detroit_wh
    WAREHOUSE_SIZE = 'XSMALL'
    AUTO_SUSPEND = 60
    AUTO_RESUME = TRUE
    INITIALLY_SUSPENDED = TRUE;
USE WAREHOUSE detroit_wh;

CREATE DATABASE IF NOT EXISTS detroit_addr;
USE DATABASE detroit_addr;

CREATE SCHEMA IF NOT EXISTS raw;      -- files exactly as the City publishes them, all text
CREATE SCHEMA IF NOT EXISTS staging;  -- typed and standardized
CREATE SCHEMA IF NOT EXISTS dq;       -- reconciliation, rules, results, exceptions, correction queue

-- Gzipped CSV with a header row. Quoted fields may contain commas and line breaks.
CREATE OR REPLACE FILE FORMAT raw.csv_gz
    TYPE = CSV
    COMPRESSION = GZIP
    SKIP_HEADER = 1
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    EMPTY_FIELD_AS_NULL = TRUE;

CREATE STAGE IF NOT EXISTS raw.landing
    FILE_FORMAT = raw.csv_gz
    ENCRYPTION = (TYPE = 'SNOWFLAKE_SSE')
    DIRECTORY = (ENABLE = TRUE);

-- Next: upload data/addresses.csv.gz, data/buildings.csv.gz and data/parcels.csv.gz to
-- DETROIT_ADDR > RAW > Stages > LANDING (Snowsight: "+ Files"), then run 01_load_raw.sql.
