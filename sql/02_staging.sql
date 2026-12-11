-- Step 2: typed, standardized copies of the raw tables.
-- Standards applied: IDs and numbers cast with TRY_TO_NUMBER (bad values become NULL and are
-- caught by the checks), text trimmed of spaces, tabs and line breaks, street parts upper-cased,
-- empty strings turned into NULL.

USE ROLE SYSADMIN;
USE WAREHOUSE detroit_wh;
USE DATABASE detroit_addr;

CREATE OR REPLACE TABLE staging.addresses AS
WITH typed AS (
    SELECT
        TRY_TO_NUMBER(address_id)                              AS address_id,
        TRY_TO_NUMBER(unit_id)                                 AS unit_id,
        TRY_TO_NUMBER(building_id)                             AS building_id,
        NULLIF(TRIM(parcel_id, ' \t\r\n'), '')                 AS parcel_id,
        TRY_TO_NUMBER(street_number)                           AS street_number,
        NULLIF(UPPER(TRIM(street_prefix, ' \t\r\n')), '')      AS street_prefix,
        NULLIF(UPPER(TRIM(street_name, ' \t\r\n')), '')        AS street_name,
        NULLIF(UPPER(TRIM(street_type, ' \t\r\n')), '')        AS street_type,
        NULLIF(UPPER(TRIM(unit_type, ' \t\r\n')), '')          AS unit_type,
        NULLIF(UPPER(TRIM(unit_number, ' \t\r\n')), '')        AS unit_number,
        NULLIF(TRIM(zip_code, ' \t\r\n'), '')                  AS zip_code,
        TRY_TO_NUMBER(council_district)                        AS council_district,
        NULLIF(TRIM(neighborhood, ' \t\r\n'), '')              AS neighborhood,
        NULLIF(TRIM(geo_source, ' \t\r\n'), '')                AS geo_source
    FROM raw.addresses
)
SELECT
    *,
    -- One comparable string per address, e.g. '8191 WOODLAWN AVE' or '15 E KIRBY APT 1226'.
    ARRAY_TO_STRING(ARRAY_CONSTRUCT_COMPACT(CAST(street_number AS VARCHAR), street_prefix, street_name,
                                            street_type, unit_type, unit_number), ' ') AS full_address
FROM typed;

CREATE OR REPLACE TABLE staging.buildings AS
SELECT
    TRY_TO_NUMBER(building_id)                  AS building_id,
    NULLIF(TRIM(parcel_id, ' \t\r\n'), '')      AS parcel_id,
    NULLIF(UPPER(TRIM(status, ' \t\r\n')), '')  AS status
FROM raw.buildings;

CREATE OR REPLACE TABLE staging.parcels AS
SELECT
    NULLIF(TRIM(parcel_id, ' \t\r\n'), '')                    AS parcel_id,
    NULLIF(UPPER(TRIM(address, ' \t\r\n')), '')               AS address,
    NULLIF(TRIM(zip_code, ' \t\r\n'), '')                     AS zip_code,
    TRY_TO_NUMBER(street_number)                              AS street_number,
    NULLIF(UPPER(TRIM(street_prefix, ' \t\r\n')), '')         AS street_prefix,
    NULLIF(UPPER(TRIM(street_name, ' \t\r\n')), '')           AS street_name,
    NULLIF(TRIM(property_class_description, ' \t\r\n'), '')   AS property_class,
    TRY_TO_NUMBER(num_buildings)                              AS num_buildings,
    TRY_TO_NUMBER(is_improved)                                AS is_improved,
    TRY_TO_NUMBER(council_district)                           AS council_district,
    NULLIF(TRIM(neighborhood, ' \t\r\n'), '')                 AS neighborhood
FROM raw.parcels;

-- Street name standard: one lookup row per distinct street name in either table, so
-- 'SAINT ANTOINE' and 'ST ANTOINE', or 'EIGHT MILE' and '8 MILE', compare as equal.
CREATE OR REPLACE TABLE staging.street_name_std AS
SELECT
    street_name,
    TRIM(
        REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(
        REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(
            ' ' || street_name || ' ',
            ' SAINT ', ' ST '), ' MOUNT ', ' MT '),
            ' FIVE ', ' 5 '), ' SIX ', ' 6 '), ' SEVEN ', ' 7 '), ' EIGHT ', ' 8 '),
            ' FIRST ', ' 1ST '), ' SECOND ', ' 2ND '), ' THIRD ', ' 3RD '), ' FOURTH ', ' 4TH '),
            ' FIFTH ', ' 5TH '), ' SIXTH ', ' 6TH '), ' SEVENTH ', ' 7TH '), ' EIGHTH ', ' 8TH '),
            ' NINTH ', ' 9TH '), ' TENTH ', ' 10TH '), ' ELEVENTH ', ' 11TH '), ' TWELFTH ', ' 12TH ')
    ) AS street_name_std
FROM (
    SELECT street_name FROM staging.addresses
    UNION
    SELECT street_name FROM staging.parcels
)
WHERE street_name IS NOT NULL;

-- How many raw values the standards changed (trimmed whitespace or line breaks).
SELECT 'addresses' AS tbl,
       COUNT_IF(parcel_id <> TRIM(parcel_id, ' \t\r\n')
             OR unit_type <> TRIM(unit_type, ' \t\r\n')
             OR unit_number <> TRIM(unit_number, ' \t\r\n')
             OR street_name <> TRIM(street_name, ' \t\r\n')) AS rows_trimmed
FROM raw.addresses
UNION ALL
SELECT 'buildings', COUNT_IF(parcel_id <> TRIM(parcel_id, ' \t\r\n')) FROM raw.buildings
UNION ALL
SELECT 'parcels', COUNT_IF(parcel_id <> TRIM(parcel_id, ' \t\r\n')) FROM raw.parcels;
