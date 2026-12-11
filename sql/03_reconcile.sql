-- Step 3: reconcile every address against the building and parcel it points to.
-- One row per address with what it matched and a single match status.

USE ROLE SYSADMIN;
USE WAREHOUSE detroit_wh;
USE DATABASE detroit_addr;

CREATE OR REPLACE TABLE dq.address_reconciliation AS
WITH b AS (
    SELECT building_id, ANY_VALUE(parcel_id) AS parcel_id
    FROM staging.buildings
    GROUP BY building_id
),
p AS (
    SELECT parcel_id, ANY_VALUE(zip_code) AS zip_code, ANY_VALUE(street_name) AS street_name,
           ANY_VALUE(address) AS address
    FROM staging.parcels
    GROUP BY parcel_id
),
sn AS (
    SELECT street_name, street_name_std FROM staging.street_name_std
)
SELECT
    a.address_id,
    a.full_address,
    a.street_name,
    a.zip_code,
    a.council_district,
    a.neighborhood,
    a.building_id,
    a.parcel_id,
    b.building_id IS NOT NULL AS building_found,
    b.parcel_id               AS building_parcel_id,
    p.parcel_id IS NOT NULL   AS parcel_found,
    p.address                 AS parcel_address,
    p.zip_code                AS parcel_zip_code,
    p.street_name             AS parcel_street_name,
    sa.street_name_std        AS street_name_std,
    sp.street_name_std        AS parcel_street_name_std,
    -- Detroit parcel IDs share their first 8 characters with their master parcel
    -- (condo units such as 07001957.002 sit on 07001957.).
    CASE
        WHEN b.building_id IS NOT NULL AND p.parcel_id IS NOT NULL
             AND b.parcel_id = a.parcel_id                          THEN 'Matched'
        WHEN b.building_id IS NOT NULL AND p.parcel_id IS NOT NULL
             AND LEFT(b.parcel_id, 8) = LEFT(a.parcel_id, 8)       THEN 'Matched to master parcel'
        WHEN b.building_id IS NOT NULL AND p.parcel_id IS NOT NULL THEN 'Conflict: building on another parcel'
        WHEN b.building_id IS NOT NULL                             THEN 'Building found, parcel not found'
        WHEN p.parcel_id IS NOT NULL                               THEN 'Parcel found, no building linked'
        ELSE 'Unmatched'
    END AS match_status
FROM staging.addresses a
LEFT JOIN b ON a.building_id = b.building_id
LEFT JOIN p ON a.parcel_id = p.parcel_id
LEFT JOIN sn sa ON sa.street_name = a.street_name
LEFT JOIN sn sp ON sp.street_name = p.street_name;

-- Reconciliation summary.
SELECT match_status,
       COUNT(*) AS addresses,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct
FROM dq.address_reconciliation
GROUP BY match_status
ORDER BY addresses DESC;
