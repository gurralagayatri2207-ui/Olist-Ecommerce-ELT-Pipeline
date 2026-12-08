"""Build STAGING, INTERMEDIATE and MART in ecommerce_dw and run the data quality checks."""
import argparse
import json
import logging
import os
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
from uuid import uuid4

import psycopg2
from dotenv import dotenv_values
from sqlalchemy.exc import SQLAlchemyError

from src.loading.ingestion import WAREHOUSE, error_details
from src.loading.postgres import create_postgres_engine
from src.transformation.runner import RunSummary, TransformationError, record_failure, run


def quality_markdown(summary: RunSummary) -> str:
    lines = ["# Olist warehouse data quality", "",
             f"**Run:** `{summary.run_id}` · **Result:** {summary.status}", ""]
    if summary.models:
        lines += ["## Models", "", "| Model | Rows | Seconds |", "|---|---:|---:|"]
        lines += [f"| {m['model']} | {m['rows']:,} | {m['seconds']} |" for m in summary.models]
        lines.append("")
    if summary.checks:
        lines += ["## Checks", "", "| Check | Severity | Result | Failing rows | Description |",
                  "|---|---|---|---:|---|"]
        for c in summary.checks:
            result = "pass" if c.passed else ("FAIL" if c.severity == "error" else "warn")
            lines.append(f"| {c.name} | {c.severity} | {result} | {c.failing_rows:,} | {c.description} |")
    return "\n".join(lines) + "\n"


def main() -> int:
    settings = {**dotenv_values(".env"), **os.environ}
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--full-refresh", action="store_true",
                        help="Rebuild even if RAW has not changed since the last successful build.")
    parser.add_argument("--log-dir", type=Path, default=settings.get("OLIST_INGEST_LOG_DIR") or "logs")
    parser.add_argument("--report-dir", type=Path, default=settings.get("OLIST_REPORT_DIR") or "data/processed")
    parser.add_argument("--database", default=WAREHOUSE, help=argparse.SUPPRESS)  # tests use a scratch database
    args = parser.parse_args()

    started = datetime.now(timezone.utc)
    run_id = f"{started:%Y%m%dT%H%M%SZ}-{uuid4().hex[:12]}"
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    logger = logging.getLogger("olist.transformation")
    try:
        args.log_dir.mkdir(parents=True, exist_ok=True)
        log_path = args.log_dir / f"olist-transform-{run_id}.log"
        handler = logging.FileHandler(log_path, encoding="utf-8")
    except OSError as error:
        logger.error("Cannot open transformation log: %s", error)
        return 1
    handler.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
    logger.addHandler(handler)

    summary = RunSummary(run_id, full_refresh=args.full_refresh)
    report: dict[str, Any] = {"run_id": run_id, "started_at": started.isoformat(), "database": args.database}
    engine = None
    try:
        engine = create_postgres_engine(database=args.database)
        with engine.begin() as connection:
            with closing(connection.connection.driver_connection.cursor()) as cursor:
                run(cursor, run_id, full_refresh=args.full_refresh, summary=summary)
    except (TransformationError, SQLAlchemyError, psycopg2.Error, OSError, ValueError) as error:
        summary.status = "failed"
        details = error_details(error) if not isinstance(error, TransformationError) else {
            "type": "TransformationError", "message": str(error)}
        if isinstance(error, psycopg2.Error) and getattr(error, "pgerror", None):
            details["detail"] = error.pgerror.strip().splitlines()[0]
        report["error"] = details
        logger.error("Transformation failed: %s", details.get("detail") or details["message"])
        if engine is not None and summary.source_fingerprint is not None:
            try:  # the build rolled back; keep a record of the failed run and its check results
                with engine.begin() as connection:
                    with closing(connection.connection.driver_connection.cursor()) as cursor:
                        record_failure(cursor, summary, details["message"], started)
            except (SQLAlchemyError, psycopg2.Error) as audit_error:
                logger.error("Could not record the failed run: %s", type(audit_error).__name__)
    finally:
        if engine is not None:
            engine.dispose()

    report.update(summary.to_dict())
    report["finished_at"] = datetime.now(timezone.utc).isoformat()
    exit_code = 1 if summary.status == "failed" else 0
    try:
        log_path.with_suffix(".json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        if summary.checks:
            args.report_dir.mkdir(parents=True, exist_ok=True)
            (args.report_dir / "olist_warehouse_quality.md").write_text(quality_markdown(summary), encoding="utf-8")
            (args.report_dir / "olist_warehouse_quality.json").write_text(
                json.dumps(summary.to_dict(), indent=2) + "\n", encoding="utf-8")
    except OSError as error:
        logger.error("Could not write reports: %s", error)
        exit_code = 1
    errors, warnings = len(summary.failed_errors), len(summary.warnings)
    logger.info("Result: %s | models=%d | checks=%d (errors failed=%d, warnings=%d) | report=%s",
                summary.status, len(summary.models), len(summary.checks), errors, warnings,
                log_path.with_suffix(".json"))
    logger.removeHandler(handler)
    handler.close()
    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())
