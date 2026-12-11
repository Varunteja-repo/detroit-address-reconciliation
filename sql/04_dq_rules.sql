-- Step 4: the data quality standard, written down as rules.
-- Each rule has a dimension, a severity and the highest failure rate it may have and still pass.
-- Thresholds are this project's own targets; change them here and rerun step 5.

USE ROLE SYSADMIN;
USE WAREHOUSE detroit_wh;
USE DATABASE detroit_addr;

CREATE OR REPLACE TABLE dq.rules (
    rule_id      VARCHAR,
    table_name   VARCHAR,
    dimension    VARCHAR,
    rule_name    VARCHAR,
    severity     VARCHAR,
    max_fail_pct NUMBER(6, 2)
);

INSERT INTO dq.rules VALUES
    ('ADR-01', 'addresses', 'Completeness', 'Street number missing',                         'High',   0.50),
    ('ADR-02', 'addresses', 'Completeness', 'Street name missing',                           'High',   0.50),
    ('ADR-03', 'addresses', 'Validity',     'ZIP missing or not a Detroit 482xx ZIP',        'Medium', 0.50),
    ('ADR-04', 'addresses', 'Uniqueness',   'Same street address, unit and ZIP appears twice', 'Medium', 0.10),
    ('ADR-05', 'addresses', 'Integrity',    'Building ID not found in buildings',            'High',   0.00),
    ('ADR-06', 'addresses', 'Integrity',    'Parcel ID missing',                             'High',   0.50),
    ('ADR-07', 'addresses', 'Integrity',    'Parcel ID not found in parcels',                'High',   0.50),
    ('ADR-08', 'addresses', 'Consistency',  'Address and its building are on different parcels', 'High', 0.50),
    ('ADR-09', 'addresses', 'Consistency',  'ZIP differs from parcel ZIP',                   'Medium', 1.00),
    ('ADR-10', 'addresses', 'Consistency',  'Standardized street name differs from parcel',  'Low',    5.00),
    ('ADR-11', 'addresses', 'Validity',     'Raw value had stray spaces or line breaks',     'Low',    0.01),
    ('ADR-12', 'addresses', 'Consistency',  'Address on a sub-parcel of its building''s parcel', 'Low',   2.00),
    ('BLD-01', 'buildings', 'Uniqueness',   'Building ID repeated',                          'High',   0.00),
    ('BLD-02', 'buildings', 'Integrity',    'Building parcel not found in parcels',          'Medium', 1.00),
    ('BLD-03', 'buildings', 'Completeness', 'Building on a parcel with no address',          'Medium', 0.10),
    ('BLD-04', 'buildings', 'Validity',     'Raw parcel ID had stray spaces or line breaks', 'Low',    0.00),
    ('PCL-01', 'parcels',   'Uniqueness',   'Parcel ID repeated',                            'High',   0.00),
    ('PCL-02', 'parcels',   'Consistency',  'Assessor lists buildings but no footprint',     'Medium', 2.00),
    ('PCL-03', 'parcels',   'Consistency',  'Footprint exists but assessor lists none',      'Medium', 2.00),
    ('PCL-04', 'parcels',   'Completeness', 'Improved parcel has no address',                'Medium', 2.00),
    ('PCL-05', 'parcels',   'Validity',     'ZIP missing or not a Detroit 482xx ZIP',        'Medium', 0.50);

SELECT * FROM dq.rules ORDER BY rule_id;
