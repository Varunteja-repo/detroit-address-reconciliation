# Detroit Address & Building Data Reconciliation (Snowflake, SQL)

SQL in Snowflake that reviews and reconciles **486,895 City of Detroit address records** against
**363,673 building footprints** and **377,940 parcels** from the Detroit Open Data Portal. It
applies a written data quality standard of 21 rules and flags missing and mismatched records in
a prioritized correction queue.

## Data

All three come from the City of Detroit Open Data Portal ([data.detroitmi.gov](https://data.detroitmi.gov)),
pulled December 2026 with `scripts/download.py` and stored here unchanged in `data/`.

| File | Source layer | Records | Key fields |
|---|---|---:|---|
| `addresses.csv.gz` | Base Unit Layers: Addresses | 486,895 | address_id, building_id, parcel_id, street parts, ZIP |
| `buildings.csv.gz` | Base Unit Layers: Buildings | 363,673 | building_id, parcel_id, status |
| `parcels.csv.gz` | Parcels (Current) | 377,940 | parcel_id, address, ZIP, assessor building count |

Each address points to a building and a parcel, and each building points to a parcel. The
project checks whether those links hold.

## Pipeline

```
data/*.csv.gz ─► RAW (all text, exactly as published)
              ─► STAGING (typed, trimmed, upper-cased, street names standardized)
              ─► DQ.ADDRESS_RECONCILIATION (one row per address, match status)
              ─► DQ.RULES ─► DQ.EXCEPTIONS (one row per failed check) ─► DQ.RESULTS (pass/fail history)
              ─► DQ.CORRECTION_QUEUE (one row per address to fix, priority and reasons)
```

| Step | File | What it does |
|---|---|---|
| 0 | `sql/00_setup.sql` | Warehouse (XS, auto-suspend 60s), database, `raw` / `staging` / `dq` schemas, file format, stage |
| 1 | `sql/01_load_raw.sql` | `COPY INTO` three raw tables, then compares row counts with the source |
| 2 | `sql/02_staging.sql` | `TRY_TO_NUMBER` casts, trims spaces and line breaks, builds a comparable `full_address`, street-name lookup (SAINT→ST, EIGHT MILE→8 MILE, SIXTH→6TH) |
| 3 | `sql/03_reconcile.sql` | Joins every address to its building and parcel and assigns a match status |
| 4 | `sql/04_dq_rules.sql` | The standard: 21 rules with dimension, severity and allowed failure rate |
| 5 | `sql/05_dq_checks.sql` | Runs every rule into `dq.exceptions`, scores the run into `dq.results` |
| 6 | `sql/06_reports.sql` | Correction queue view, scorecard, flags by council district and neighborhood |

## Run it in Snowflake

1. In Snowsight, open a SQL worksheet, paste `sql/00_setup.sql` and click **Run All**.
2. Go to **Data » Databases » DETROIT_ADDR » RAW » Stages » LANDING**, click **+ Files** and
   upload the three files in `data/`.
   (Or from SnowSQL / Snowflake CLI: `PUT file://data/*.csv.gz @detroit_addr.raw.landing AUTO_COMPRESS=FALSE;`)
3. Run `01` through `06` in order, each in a worksheet with **Run All**. Step 1 ends with a load
   check that should say `OK` for all three tables. **Run All** shows only the last result, so in
   step 6 put the cursor on each report query and press Cmd/Ctrl+Enter to see it.

## Data quality standard

| Rule | Dimension | Check | Severity |
|---|---|---|---|
| ADR-01 | Completeness | Street number missing | High |
| ADR-02 | Completeness | Street name missing | High |
| ADR-03 | Validity | ZIP missing or not a Detroit 482xx ZIP | Medium |
| ADR-04 | Uniqueness | Same street address, unit and ZIP appears twice | Medium |
| ADR-05 | Integrity | Building ID not found in buildings | High |
| ADR-06 | Integrity | Parcel ID missing | High |
| ADR-07 | Integrity | Parcel ID not found in parcels | High |
| ADR-08 | Consistency | Address and its building are on different parcels | High |
| ADR-09 | Consistency | ZIP differs from parcel ZIP | Medium |
| ADR-10 | Consistency | Standardized street name differs from parcel | Low |
| ADR-11 | Validity | Raw value had stray spaces or line breaks | Low |
| ADR-12 | Consistency | Address on a sub-parcel (condo unit) of its building's parcel | Low |
| BLD-01 | Uniqueness | Building ID repeated | High |
| BLD-02 | Integrity | Building parcel not found in parcels | Medium |
| BLD-03 | Completeness | Building on a parcel with no address | Medium |
| BLD-04 | Validity | Raw parcel ID had stray spaces or line breaks | Low |
| PCL-01 | Uniqueness | Parcel ID repeated | High |
| PCL-02 | Consistency | Assessor lists buildings but no footprint exists | Medium |
| PCL-03 | Consistency | Footprint exists but assessor lists no buildings | Medium |
| PCL-04 | Completeness | Improved parcel has no address | Medium |
| PCL-05 | Validity | Parcel ZIP missing or not a Detroit 482xx ZIP | Medium |

Each rule has a maximum failure rate (`dq.rules.max_fail_pct`); a run marks it PASS or FAIL and
appends to `dq.results`, so later runs show whether quality is improving. Only High and Medium
failures create work in the correction queue; Low findings are reported but not queued.

## Results (December 2026 data, run in Snowflake)

Load check after `COPY INTO` (step 1): every table matches the source count.

![Snowflake load check](docs/snowflake_load_check.png)

Headline numbers (step 6):

![Snowflake headline numbers](docs/snowflake_headline.png)

**Reconciliation of 486,895 addresses**

| Match status | Addresses | Share |
|---|---:|---:|
| Matched (address, building and parcel agree) | 329,054 | 67.6% |
| Parcel found, no building linked | 144,723 | 29.7% |
| Conflict: building on another parcel | 6,432 | 1.3% |
| Matched to master parcel (condo unit) | 5,144 | 1.1% |
| Building found, parcel not found | 962 | 0.2% |
| Unmatched | 580 | 0.1% |

**Scorecard: 15 of 21 rules pass, 6 fail** (the 6 failures plus the closest passes)

| Rule | Failed | Rate | Limit | Status |
|---|---:|---:|---:|---|
| ADR-08 Address and building on different parcels | 6,787 | 1.39% | 0.50% | FAIL |
| ADR-09 ZIP differs from parcel ZIP | 8,660 | 1.78% | 1.00% | FAIL |
| ADR-05 Building ID not found | 426 | 0.09% | 0.00% | FAIL |
| PCL-02 Assessor lists buildings, no footprint | 9,758 | 2.58% | 2.00% | FAIL |
| PCL-03 Footprint exists, assessor lists none | 11,796 | 3.12% | 2.00% | FAIL |
| BLD-04 Parcel ID with stray line break | 4 | 0.001% | 0% | FAIL |
| ADR-07 Parcel ID not found | 1,459 | 0.30% | 0.50% | PASS |
| ADR-03 Address ZIP missing or invalid | 1,415 | 0.29% | 0.50% | PASS |
| PCL-05 Parcel ZIP missing or invalid | 1,702 | 0.45% | 0.50% | PASS |

The full scorecard is report 1 in step 6.

**Correction queue:** 18,165 addresses (3.7%) flagged for correction, 8,346 of them High priority.
Council District 5 has the highest flag rate (7.1% of its addresses, against 1.9% to 3.9% in
the other districts). The neighborhoods with the most High-priority fixes are Elmwood Park,
Moross-Morang, Downtown, Midtown and Brush Park.

Other findings:
- Parcel and address IDs are unique, and no address is missing a street number.
- 4 building parcel IDs and 38 address fields had trailing spaces or line breaks, which break
  joins until trimmed.
- 60 parcels carry ZIPs that do not exist (for example 48200).

## Repository

```
data/       source files as published (gzipped CSV)
docs/       screenshots of the Snowflake run
sql/        Snowflake SQL, steps 00–06
scripts/    download.py refreshes data/ from the City's API
            test_sql_locally.py dry-runs sql/01–06 in DuckDB (via sqlglot) and self-checks the results
```

Refresh the data (Python 3.10+; prints row counts):

```bash
python scripts/download.py
```

Dry-run the SQL without Snowflake:

```bash
uv run --with duckdb --with sqlglot python scripts/test_sql_locally.py
```

## Tools

Snowflake (SQL, stages, `COPY INTO`, `QUALIFY`, `LISTAGG`, `TRY_TO_NUMBER`), Python for the
download, DuckDB and sqlglot for the local dry run.
