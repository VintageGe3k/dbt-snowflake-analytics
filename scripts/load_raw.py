"""
Load the generated CSVs into the RAW layer of the warehouse.

Everything lands as VARCHAR, exactly as an EL tool (Fivetran, Airbyte, a
COPY INTO from S3...) would deliver it. Typing and cleaning happen in dbt's
staging layer, not here.

    # Snowflake (reads SNOWFLAKE_* env vars, see README)
    python scripts/load_raw.py --target snowflake

    # Local DuckDB file, used for CI and quick local development
    python scripts/load_raw.py --target duckdb
"""
import argparse
import csv
import os
from pathlib import Path

TABLES = ["members", "eligibility", "pharmacy_claims", "pharmacies", "formulary", "ndc_reference"]
SCHEMAS = {"members": "enrollment", "eligibility": "enrollment",
           "pharmacy_claims": "pbm", "pharmacies": "pbm", "formulary": "pbm",
           "ndc_reference": "drug_reference"}


def load_duckdb(data_dir: Path, db_path: str):
    import duckdb
    con = duckdb.connect(db_path)
    for t in TABLES:
        schema = f"raw_{SCHEMAS[t]}"
        con.execute(f"create schema if not exists {schema}")
        con.execute(
            f"create or replace table {schema}.{t} as "
            f"select * from read_csv('{data_dir / (t + '.csv')}', all_varchar=true, header=true)"
        )
        n = con.execute(f"select count(*) from {schema}.{t}").fetchone()[0]
        print(f"  {schema}.{t:<14} {n:>7,} rows")
    con.close()


def load_snowflake(data_dir: Path):
    import snowflake.connector

    con = snowflake.connector.connect(
        account=os.environ["SNOWFLAKE_ACCOUNT"],
        user=os.environ["SNOWFLAKE_USER"],
        password=os.environ.get("SNOWFLAKE_PASSWORD"),
        authenticator=os.environ.get("SNOWFLAKE_AUTHENTICATOR", "snowflake"),
        role=os.environ.get("SNOWFLAKE_LOADER_ROLE", "LOADER"),
        warehouse=os.environ.get("SNOWFLAKE_WAREHOUSE", "LOADING_WH"),
        database=os.environ.get("SNOWFLAKE_RAW_DATABASE", "RAW"),
    )
    cur = con.cursor()
    for t in TABLES:
        schema = SCHEMAS[t].upper()
        path = data_dir / f"{t}.csv"
        with path.open() as f:
            cols = next(csv.reader(f))
        col_defs = ", ".join(f'"{c.upper()}" varchar' for c in cols)
        cur.execute(f"create schema if not exists {schema}")
        cur.execute(f"use schema {schema}")
        cur.execute(f"create or replace table {schema}.{t.upper()} ({col_defs})")
        cur.execute(f"put file://{path.resolve()} @%{t.upper()} overwrite=true")
        cur.execute(
            f"copy into {t.upper()} from @%{t.upper()} "
            "file_format = (type = csv skip_header = 1 field_optionally_enclosed_by = '\"' "
            "empty_field_as_null = true) purge = true"
        )
        n = cur.execute(f"select count(*) from {t.upper()}").fetchone()[0]
        print(f"  RAW.{schema}.{t.upper():<14} {n:>7,} rows")
    con.close()


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--target", choices=["snowflake", "duckdb"], required=True)
    p.add_argument("--data-dir", default="data/raw", type=Path)
    p.add_argument("--duckdb-path", default="summit_rx.duckdb")
    a = p.parse_args()
    print(f"Loading raw data into {a.target}")
    if a.target == "duckdb":
        load_duckdb(a.data_dir, a.duckdb_path)
    else:
        load_snowflake(a.data_dir)
