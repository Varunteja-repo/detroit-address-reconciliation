"""Dry-run the Snowflake SQL on this machine before running it in Snowflake.

Translates sql/01-06 from Snowflake SQL to DuckDB with sqlglot, loads data/*.csv.gz the way
COPY INTO does (positionally, all text), runs every step and checks the results.
Snowflake-only statements (USE, LIST, COPY, warehouse/stage setup) are skipped.

Usage: uv run --with duckdb --with sqlglot python scripts/test_sql_locally.py
"""
from pathlib import Path

import duckdb
import sqlglot
from sqlglot import exp

ROOT = Path(__file__).resolve().parent.parent
EXPECTED = {"addresses": 486895, "buildings": 363673, "parcels": 377940}

con = duckdb.connect()
for schema in ("raw", "staging", "dq"):
    con.execute(f"CREATE SCHEMA {schema}")


def run(path):
    """Run one SQL file; return the result of each SELECT it ends with."""
    shown = []
    for stmt in sqlglot.parse(path.read_text(), read="snowflake"):
        if stmt is None or isinstance(stmt, (exp.Use, exp.Command, exp.Copy)) or \
                stmt.sql(dialect="snowflake").upper().startswith(("LIST", "PUT")):
            continue
        cur = con.execute(stmt.sql(dialect="duckdb"))
        rows = cur.fetchall()  # always drain, so the connection is free for the next statement
        if isinstance(stmt, (exp.Select, exp.Union)):
            shown.append(([d[0] for d in cur.description], rows))
    return shown


def show(cols, rows, limit=25):
    print(" | ".join(cols))
    for r in rows[:limit]:
        print(" | ".join("" if v is None else str(v) for v in r))


# Step 1: create raw tables from the DDL, then load each file positionally like COPY INTO.
run(ROOT / "sql" / "01_load_raw.sql")
for t in EXPECTED:
    con.execute(f"INSERT INTO raw.{t} SELECT * FROM read_csv('{ROOT / 'data' / (t + '.csv.gz')}', "
                "all_varchar = true, header = true, quote = '\"', escape = '\"')")
    n = con.execute(f"SELECT COUNT(*) FROM raw.{t}").fetchall()[0][0]
    assert n == EXPECTED[t], f"raw.{t}: {n} rows, expected {EXPECTED[t]}"

for step in ("02_staging", "03_reconcile", "04_dq_rules", "05_dq_checks", "06_reports"):
    print(f"\n===== {step}")
    for cols, rows in run(ROOT / "sql" / f"{step}.sql"):
        show(cols, rows)
        print()

# Self-checks against independent queries.
q = lambda s: con.execute(s).fetchall()[0][0]
assert q("SELECT COUNT(*) FROM dq.address_reconciliation") == EXPECTED["addresses"]
assert q("SELECT COUNT(*) FROM dq.rules") == q("SELECT COUNT(DISTINCT rule_id) FROM dq.results")
assert q("SELECT COUNT(*) FROM dq.exceptions WHERE rule_id = 'ADR-07'") == q(
    "SELECT COUNT(*) FROM staging.addresses a WHERE a.parcel_id IS NOT NULL "
    "AND a.parcel_id NOT IN (SELECT parcel_id FROM staging.parcels)")
assert q("SELECT COUNT(*) FROM dq.correction_queue") == q(
    "SELECT COUNT(DISTINCT e.record_key) FROM dq.exceptions e JOIN dq.rules r USING (rule_id) "
    "WHERE r.table_name = 'addresses' AND r.severity IN ('High', 'Medium')")
print("\nAll self-checks passed.")
