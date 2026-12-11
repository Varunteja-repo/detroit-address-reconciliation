-- Step 5: run every rule. Each failing record becomes one row in dq.exceptions
-- (rule, record, what is wrong). Each run appends a pass/fail line per rule to dq.results,
-- so the standard can be tracked over time.

USE ROLE SYSADMIN;
USE WAREHOUSE detroit_wh;
USE DATABASE detroit_addr;

CREATE OR REPLACE TABLE dq.exceptions AS
-- Addresses
SELECT 'ADR-01' AS rule_id, CAST(address_id AS VARCHAR) AS record_key, 'no street number' AS detail
FROM staging.addresses WHERE street_number IS NULL
UNION ALL
SELECT 'ADR-02', CAST(address_id AS VARCHAR), 'no street name'
FROM staging.addresses WHERE street_name IS NULL
UNION ALL
SELECT 'ADR-03', CAST(address_id AS VARCHAR), 'ZIP is ' || COALESCE(zip_code, 'missing')
FROM staging.addresses WHERE zip_code IS NULL OR NOT REGEXP_LIKE(zip_code, '482[0-9]{2}')
UNION ALL
SELECT 'ADR-04', CAST(address_id AS VARCHAR), full_address || ' ' || COALESCE(zip_code, '') || ' appears '
       || CAST(COUNT(*) OVER (PARTITION BY full_address, zip_code) AS VARCHAR) || ' times'
FROM staging.addresses
WHERE full_address <> ''
QUALIFY COUNT(*) OVER (PARTITION BY full_address, zip_code) > 1
UNION ALL
SELECT 'ADR-05', CAST(address_id AS VARCHAR), 'building ' || CAST(building_id AS VARCHAR) || ' does not exist'
FROM dq.address_reconciliation WHERE building_id IS NOT NULL AND NOT building_found
UNION ALL
SELECT 'ADR-06', CAST(address_id AS VARCHAR), 'no parcel ID'
FROM dq.address_reconciliation WHERE parcel_id IS NULL
UNION ALL
SELECT 'ADR-07', CAST(address_id AS VARCHAR), 'parcel ' || parcel_id || ' does not exist'
FROM dq.address_reconciliation WHERE parcel_id IS NOT NULL AND NOT parcel_found
UNION ALL
SELECT 'ADR-08', CAST(address_id AS VARCHAR), 'address parcel ' || parcel_id || ', building parcel ' || building_parcel_id
FROM dq.address_reconciliation
WHERE parcel_id IS NOT NULL AND building_parcel_id IS NOT NULL
  AND LEFT(parcel_id, 8) <> LEFT(building_parcel_id, 8)
UNION ALL
SELECT 'ADR-09', CAST(address_id AS VARCHAR), 'address ZIP ' || zip_code || ', parcel ZIP ' || parcel_zip_code
FROM dq.address_reconciliation
WHERE zip_code IS NOT NULL AND parcel_zip_code IS NOT NULL AND LEFT(zip_code, 5) <> LEFT(parcel_zip_code, 5)
UNION ALL
SELECT 'ADR-10', CAST(address_id AS VARCHAR), 'address street ' || street_name || ', parcel street ' || parcel_street_name
FROM dq.address_reconciliation
-- Equal after standardizing, or one contains the other ('CAMPAU FARMS' vs 'CAMPAU FARMS CIRCLE'), passes.
WHERE street_name_std IS NOT NULL AND parcel_street_name_std IS NOT NULL
  AND NOT CONTAINS(parcel_street_name_std, street_name_std)
  AND NOT CONTAINS(street_name_std, parcel_street_name_std)
UNION ALL
SELECT 'ADR-11', TRIM(address_id, ' \t\r\n'), 'trimmed on load'
FROM raw.addresses
WHERE parcel_id <> TRIM(parcel_id, ' \t\r\n') OR street_name <> TRIM(street_name, ' \t\r\n')
   OR unit_type <> TRIM(unit_type, ' \t\r\n') OR unit_number <> TRIM(unit_number, ' \t\r\n')
UNION ALL
SELECT 'ADR-12', CAST(address_id AS VARCHAR), 'address parcel ' || parcel_id || ', building master parcel ' || building_parcel_id
FROM dq.address_reconciliation
WHERE parcel_id IS NOT NULL AND building_parcel_id IS NOT NULL
  AND parcel_id <> building_parcel_id AND LEFT(parcel_id, 8) = LEFT(building_parcel_id, 8)
-- Buildings
UNION ALL
SELECT 'BLD-01', CAST(building_id AS VARCHAR), 'appears ' || CAST(COUNT(*) OVER (PARTITION BY building_id) AS VARCHAR) || ' times'
FROM staging.buildings
QUALIFY COUNT(*) OVER (PARTITION BY building_id) > 1
UNION ALL
SELECT 'BLD-02', CAST(b.building_id AS VARCHAR), 'parcel ' || b.parcel_id || ' does not exist'
FROM staging.buildings b
WHERE b.parcel_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM staging.parcels p WHERE p.parcel_id = b.parcel_id)
UNION ALL
-- Garages and sheds often have no address of their own, so only flag buildings whose
-- parcel has no address at all.
SELECT 'BLD-03', CAST(b.building_id AS VARCHAR), 'parcel ' || COALESCE(b.parcel_id, 'missing') || ' has no address'
FROM staging.buildings b
WHERE NOT EXISTS (SELECT 1 FROM staging.addresses a WHERE a.building_id = b.building_id)
  AND NOT EXISTS (SELECT 1 FROM staging.addresses a WHERE a.parcel_id = b.parcel_id)
UNION ALL
SELECT 'BLD-04', TRIM(building_id, ' \t\r\n'), 'parcel ID trimmed on load'
FROM raw.buildings WHERE parcel_id <> TRIM(parcel_id, ' \t\r\n')
-- Parcels
UNION ALL
SELECT 'PCL-01', parcel_id, 'appears ' || CAST(COUNT(*) OVER (PARTITION BY parcel_id) AS VARCHAR) || ' times'
FROM staging.parcels
QUALIFY COUNT(*) OVER (PARTITION BY parcel_id) > 1
UNION ALL
SELECT 'PCL-02', p.parcel_id, 'assessor lists ' || CAST(p.num_buildings AS VARCHAR) || ' building(s), no footprint'
FROM staging.parcels p
WHERE p.num_buildings > 0
  AND NOT EXISTS (SELECT 1 FROM staging.buildings b WHERE b.parcel_id = p.parcel_id)
UNION ALL
SELECT 'PCL-03', p.parcel_id, 'footprint exists, assessor lists none'
FROM staging.parcels p
WHERE COALESCE(p.num_buildings, 0) = 0
  AND EXISTS (SELECT 1 FROM staging.buildings b WHERE b.parcel_id = p.parcel_id)
UNION ALL
SELECT 'PCL-04', p.parcel_id, 'improved parcel, no address'
FROM staging.parcels p
WHERE p.is_improved = 1
  AND NOT EXISTS (SELECT 1 FROM staging.addresses a WHERE a.parcel_id = p.parcel_id)
UNION ALL
SELECT 'PCL-05', parcel_id, 'ZIP is ' || COALESCE(zip_code, 'missing')
FROM staging.parcels WHERE zip_code IS NULL OR NOT REGEXP_LIKE(zip_code, '482[0-9]{2}');

-- Score this run against the standard and keep the history.
CREATE TABLE IF NOT EXISTS dq.results (
    run_at          TIMESTAMP_LTZ,
    rule_id         VARCHAR,
    records_checked NUMBER,
    records_failed  NUMBER,
    fail_pct        NUMBER(8, 3),
    max_fail_pct    NUMBER(6, 2),
    status          VARCHAR
);

INSERT INTO dq.results
WITH checked AS (
    SELECT 'addresses' AS table_name, COUNT(*) AS n FROM staging.addresses
    UNION ALL SELECT 'buildings', COUNT(*) FROM staging.buildings
    UNION ALL SELECT 'parcels',   COUNT(*) FROM staging.parcels
),
failed AS (
    SELECT rule_id, COUNT(DISTINCT record_key) AS n FROM dq.exceptions GROUP BY rule_id
),
scored AS (
    SELECT r.rule_id, c.n AS records_checked, COALESCE(f.n, 0) AS records_failed,
           ROUND(100 * COALESCE(f.n, 0) / c.n, 3) AS fail_pct, r.max_fail_pct
    FROM dq.rules r
    JOIN checked c ON c.table_name = r.table_name
    LEFT JOIN failed f ON f.rule_id = r.rule_id
)
SELECT CURRENT_TIMESTAMP(), rule_id, records_checked, records_failed, fail_pct, max_fail_pct,
       IFF(fail_pct <= max_fail_pct, 'PASS', 'FAIL')
FROM scored;
