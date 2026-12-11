-- Step 1: load the three Detroit Open Data files from the stage into raw tables.
-- Every column lands as text so nothing is rejected or silently converted on load;
-- typing and cleaning happen in step 2 where the problems can be counted.

USE ROLE SYSADMIN;
USE WAREHOUSE detroit_wh;
USE DATABASE detroit_addr;

LIST @raw.landing;

-- Column order matches the CSV header order written by scripts/download.py.
CREATE OR REPLACE TABLE raw.addresses (
    address_id       VARCHAR,
    unit_id          VARCHAR,
    building_id      VARCHAR,
    parcel_id        VARCHAR,
    street_number    VARCHAR,
    street_prefix    VARCHAR,
    street_name      VARCHAR,
    street_type      VARCHAR,
    unit_type        VARCHAR,
    unit_number      VARCHAR,
    zip_code         VARCHAR,
    council_district VARCHAR,
    neighborhood     VARCHAR,
    geo_source       VARCHAR
);

CREATE OR REPLACE TABLE raw.buildings (
    building_id VARCHAR,
    parcel_id   VARCHAR,
    status      VARCHAR
);

CREATE OR REPLACE TABLE raw.parcels (
    parcel_id                  VARCHAR,
    address                    VARCHAR,
    zip_code                   VARCHAR,
    street_number              VARCHAR,
    street_prefix              VARCHAR,
    street_name                VARCHAR,
    property_class_description VARCHAR,
    num_buildings              VARCHAR,
    is_improved                VARCHAR,
    council_district           VARCHAR,
    neighborhood               VARCHAR
);

COPY INTO raw.addresses FROM @raw.landing FILES = ('addresses.csv.gz') ON_ERROR = ABORT_STATEMENT;
COPY INTO raw.buildings FROM @raw.landing FILES = ('buildings.csv.gz') ON_ERROR = ABORT_STATEMENT;
COPY INTO raw.parcels   FROM @raw.landing FILES = ('parcels.csv.gz')   ON_ERROR = ABORT_STATEMENT;

-- Load check: row counts must equal the counts the City's API reported at download time.
SELECT tbl, loaded_rows, expected_rows, IFF(loaded_rows = expected_rows, 'OK', 'MISMATCH') AS load_check
FROM (
    SELECT 'addresses' AS tbl, COUNT(*) AS loaded_rows, 486895 AS expected_rows FROM raw.addresses
    UNION ALL SELECT 'buildings', COUNT(*), 363673 FROM raw.buildings
    UNION ALL SELECT 'parcels',   COUNT(*), 377940 FROM raw.parcels
);
