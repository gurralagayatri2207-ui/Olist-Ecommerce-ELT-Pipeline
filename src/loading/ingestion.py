"""Load immutable Olist file versions into PostgreSQL RAW tables."""
import csv
import os
from contextlib import closing
from dataclasses import dataclass
from hashlib import sha256
from pathlib import Path
from typing import Any

import psycopg2
from dotenv import dotenv_values
from psycopg2 import errors, sql
from sqlalchemy import exc
from sqlalchemy.engine import Engine

from src.extraction.csv_files import discover, read_csv
from src.loading.postgres import create_postgres_engine

WAREHOUSE = os.getenv("POSTGRES_DB") or dotenv_values(".env").get("POSTGRES_DB") or "ecommerce_dw"
RAW_DDL = Path(__file__).resolve().parents[2] / "sql" / "002_raw_olist.sql"


class IngestionError(RuntimeError):
    """An expected ingestion failure with a message safe for operational reports."""


@dataclass(frozen=True)
class Source:
    table: str
    name: str
    snapshot: Path
    columns: tuple[str, ...]
    digest: str
    size: int
    rows: int


def snapshot_source(table: str, source: Path, expected: set[str], directory: Path) -> Source:
    snapshot = directory / source.name
    digest = sha256()
    size = 0
    with source.open("rb") as original, snapshot.open("xb") as copy:
        for chunk in iter(lambda: original.read(1024 * 1024), b""):
            copy.write(chunk)
            digest.update(chunk)
            size += len(chunk)

    with snapshot.open(encoding="utf-8-sig", newline="") as stream:
        header, records = read_csv(stream)
        if set(header) != expected:
            missing = sorted(expected - set(header))
            extra = sorted(set(header) - expected)
            raise IngestionError(f"Header mismatch. Missing columns: {missing}. Unexpected columns: {extra}.")
        rows = sum(1 for _ in records)
        if not rows:
            raise IngestionError("The CSV contains no data records.")
    return Source(table, source.name, snapshot, tuple(header), digest.hexdigest(), size, rows)


def preflight(
    directory: Path, manifest: dict[str, Any], snapshots: Path, report: dict[str, Any]
) -> list[Source]:
    sources = []
    files = discover(directory, [spec["file"] for spec in manifest.values()])
    for table, spec in manifest.items():
        name = spec["file"]
        item = {"file": name, "table": f"raw.{table}", "status": "unverified",
                "source_rows": None, "loaded_rows": None}
        report["files"].append(item)
        try:
            if name not in files:
                raise IngestionError("Expected CSV file is missing.")
            source = snapshot_source(table, files[name], set(spec["columns"]), snapshots)
        except (OSError, ValueError, IngestionError, csv.Error) as error:
            item.update(status="source_error", error=str(error))
            continue
        sources.append(source)
        item.update(status="verified", source_rows=source.rows, source_bytes=source.size,
                    sha256=source.digest, columns=list(source.columns))
    if len(sources) != len(manifest):
        raise IngestionError("Source verification failed. PostgreSQL was not modified.")
    return sources


def ensure_database(engine: Engine) -> None:
    try:
        with engine.connect() as connection:
            connection.exec_driver_sql("SELECT 1")
        return
    except exc.OperationalError as error:
        driver_error = error.orig
        # libpq can omit a SQLSTATE for startup errors. Confirm existence in
        # pg_database before attempting creation in either case.
        if getattr(driver_error, "pgcode", None) not in (None, "3D000"):
            raise
        connection_error = error

    maintenance = create_postgres_engine(database="postgres")
    try:
        with maintenance.connect().execution_options(isolation_level="AUTOCOMMIT") as connection:
            with closing(connection.connection.driver_connection.cursor()) as cursor:
                cursor.execute("SELECT 1 FROM pg_database WHERE datname = %s", (WAREHOUSE,))
                if cursor.fetchone() is not None:
                    raise connection_error
                try:
                    cursor.execute(sql.SQL("CREATE DATABASE {}").format(sql.Identifier(WAREHOUSE)))
                except errors.DuplicateDatabase:
                    # A concurrent invocation may create it after the catalog check.
                    pass
    finally:
        maintenance.dispose()

    with engine.connect() as connection:
        connection.exec_driver_sql("SELECT 1")


def reconcile(cursor: Any, source: Source) -> int:
    table = sql.Identifier("raw", source.table)
    cursor.execute(
        sql.SQL("""
            SELECT count(*), min(_source_record), max(_source_record)
            FROM {} WHERE _source_sha256 = %s
        """).format(table),
        (source.digest,),
    )
    count, first, last = cursor.fetchone()
    if (count, first, last) != (source.rows, 1, source.rows):
        raise IngestionError(
            f"{source.name}: expected {source.rows} contiguous records, found {count}."
        )
    return count


def load_source(cursor: Any, source: Source) -> tuple[str, int]:
    cursor.execute("""
        SELECT source_rows, source_bytes FROM raw.olist_ingested_files
        WHERE source_file = %s AND source_sha256 = %s
    """, (source.name, source.digest))
    existing = cursor.fetchone()
    if existing is not None:
        if existing != (source.rows, source.size):
            raise IngestionError(f"{source.name}: the committed file metadata disagrees with the source.")
        return "already_loaded", reconcile(cursor, source)

    columns = sql.SQL(", ").join(map(sql.Identifier, source.columns))
    fields = sql.SQL(", ").join(
        sql.SQL("{} text NOT NULL").format(sql.Identifier(column)) for column in source.columns
    )
    buffer_name = sql.Identifier(f"olist_ingest_{source.table}")
    buffer_table = sql.Identifier("pg_temp", f"olist_ingest_{source.table}")
    target = sql.Identifier("raw", source.table)
    cursor.execute(sql.SQL("""
        CREATE TEMP TABLE {} (
            {}, _source_record bigint GENERATED ALWAYS AS IDENTITY
        ) ON COMMIT DROP
    """).format(buffer_name, fields))

    with source.snapshot.open("rb") as stream:
        cursor.copy_expert(sql.SQL("""
            COPY {} ({}) FROM STDIN
            WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', FORCE_NOT_NULL ({}))
        """).format(buffer_table, columns, columns), stream, size=1024 * 1024)
    if cursor.rowcount != source.rows:
        raise IngestionError(
            f"{source.name}: PostgreSQL COPY read {cursor.rowcount} records, expected {source.rows}."
        )

    cursor.execute("""
        INSERT INTO raw.olist_ingested_files (source_file, source_sha256, source_bytes, source_rows)
        VALUES (%s, %s, %s, %s)
    """, (source.name, source.digest, source.size, source.rows))
    cursor.execute(sql.SQL("""
        INSERT INTO {} ({}, _source_file, _source_sha256, _source_record)
        SELECT {}, %s, %s, _source_record FROM {}
    """).format(target, columns, columns, buffer_table), (source.name, source.digest))
    return "loaded", reconcile(cursor, source)


def activate_source(cursor: Any, source: Source) -> None:
    cursor.execute("""
        UPDATE raw.olist_ingested_files SET activated_at = clock_timestamp()
        WHERE source_file = %s AND source_sha256 = %s AND source_sha256 <> (
            SELECT source_sha256 FROM raw.olist_ingested_files WHERE source_file = %s
            ORDER BY coalesce(activated_at, loaded_at) DESC, source_sha256 DESC LIMIT 1
        )
    """, (source.name, source.digest, source.name))


def ingest(sources: list[Source], report: dict[str, Any]) -> None:
    engine = create_postgres_engine(database=WAREHOUSE)
    try:
        report["phase"] = "connect"
        ensure_database(engine)
        report["database_reachable"] = True
        report["phase"] = "load"
        outcomes = []
        with engine.begin() as connection:
            with closing(connection.connection.driver_connection.cursor()) as cursor:
                # Serialize cooperating loaders through schema setup and commit.
                cursor.execute("SELECT pg_advisory_xact_lock(1794468187, 1750492461)")
                cursor.execute(RAW_DDL.read_text(encoding="utf-8"))
                for source in sources:
                    report["active_file"] = source.name
                    outcomes.append(load_source(cursor, source))
                # Activate the exact batch, including a return to an older, already stored version.
                for source in sources:
                    activate_source(cursor, source)
                report.pop("active_file", None)
                report["phase"] = "commit"
        for item, (status, loaded_rows) in zip(report["files"], outcomes, strict=True):
            item.update(status=status, loaded_rows=loaded_rows)
    finally:
        engine.dispose()


def error_details(error: Exception) -> dict[str, str]:
    if isinstance(error, exc.DBAPIError):
        error = error.orig
    if isinstance(error, psycopg2.Error):
        details = {"type": type(error).__name__}
        if error.pgcode:
            details["sqlstate"] = error.pgcode
        messages = {
            "42501": "PostgreSQL denied a required privilege.",
            "28P01": "PostgreSQL authentication failed.",
            "3D000": "The PostgreSQL database is unavailable.",
        }
        details["message"] = messages.get(error.pgcode, "PostgreSQL operation failed.")
        return details
    return {"type": type(error).__name__, "message": str(error)}
