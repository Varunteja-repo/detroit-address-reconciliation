-- Step 6: what to fix and where.

USE ROLE SYSADMIN;
USE WAREHOUSE detroit_wh;
USE DATABASE detroit_addr;

-- Correction queue: one row per address that fails at least one High or Medium rule.
-- Low-severity findings stay in dq.exceptions and the scorecard but do not create work.
CREATE OR REPLACE VIEW dq.correction_queue AS
SELECT
    a.address_id,
    a.full_address,
    a.zip_code,
    a.council_district,
    a.neighborhood,
    a.match_status,
    CASE MIN(CASE r.severity WHEN 'High' THEN 1 WHEN 'Medium' THEN 2 ELSE 3 END)
        WHEN 1 THEN 'High' WHEN 2 THEN 'Medium' ELSE 'Low' END             AS priority,
    COUNT(*)                                                               AS issues,
    LISTAGG(e.rule_id || ' ' || e.detail, '; ') WITHIN GROUP (ORDER BY e.rule_id) AS reasons
FROM dq.exceptions e
JOIN dq.rules r ON r.rule_id = e.rule_id AND r.table_name = 'addresses' AND r.severity IN ('High', 'Medium')
JOIN dq.address_reconciliation a ON CAST(a.address_id AS VARCHAR) = e.record_key
GROUP BY a.address_id, a.full_address, a.zip_code, a.council_district, a.neighborhood, a.match_status;

-- 1. Scorecard for the latest run.
SELECT r.rule_id, r.dimension, r.rule_name, r.severity,
       s.records_checked, s.records_failed, s.fail_pct, s.max_fail_pct, s.status
FROM dq.results s
JOIN dq.rules r ON r.rule_id = s.rule_id
WHERE s.run_at = (SELECT MAX(run_at) FROM dq.results)
ORDER BY r.rule_id;

-- 2. Headline numbers.
SELECT
    (SELECT COUNT(*) FROM staging.addresses)                                  AS addresses_reviewed,
    (SELECT COUNT(*) FROM staging.buildings)                                  AS buildings_reviewed,
    (SELECT COUNT(*) FROM staging.parcels)                                    AS parcels_reviewed,
    (SELECT COUNT(*) FROM dq.address_reconciliation WHERE match_status = 'Matched') AS addresses_fully_matched,
    (SELECT COUNT(*) FROM dq.correction_queue)                                AS addresses_flagged,
    (SELECT COUNT(*) FROM dq.correction_queue WHERE priority = 'High')        AS high_priority;

-- 3. Flagged addresses by council district.
SELECT a.council_district,
       COUNT(*)                                  AS addresses,
       COUNT(q.address_id)                       AS flagged,
       ROUND(100 * COUNT(q.address_id) / COUNT(*), 2) AS pct_flagged
FROM dq.address_reconciliation a
LEFT JOIN dq.correction_queue q ON q.address_id = a.address_id
GROUP BY a.council_district
ORDER BY a.council_district;

-- 4. Neighborhoods with the most high-priority fixes.
SELECT neighborhood, COUNT(*) AS high_priority_addresses
FROM dq.correction_queue
WHERE priority = 'High'
GROUP BY neighborhood
ORDER BY high_priority_addresses DESC
LIMIT 10;

-- 5. Sample of the queue to hand to the address team.
SELECT * FROM dq.correction_queue
ORDER BY CASE priority WHEN 'High' THEN 1 WHEN 'Medium' THEN 2 ELSE 3 END, issues DESC, address_id
LIMIT 100;
