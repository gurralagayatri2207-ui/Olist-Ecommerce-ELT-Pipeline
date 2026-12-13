"""Verify or ingest Olist CSVs into ecommerce_dw.raw."""
import argparse
import csv
import json
import logging
import os
from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory
from uuid import uuid4

import psycopg2
import yaml
from dotenv import dotenv_values
from sqlalchemy.exc import SQLAlchemyError

from src.loading.ingestion import WAREHOUSE, IngestionError, error_details, ingest, preflight


def require_validation(sources, path: Path) -> None:
    result = json.loads(path.read_text(encoding="utf-8"))
    tables = result.get("tables", {})
    if result.get("status") != "passed" or any(
        tables.get(source.table, {}).get("sha256") != source.digest for source in sources
    ):
        raise IngestionError("Input differs from a successful validation. Run src.validation again.")


def main() -> int:
    settings = {**dotenv_values(".env"), **os.environ}
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=settings.get("OLIST_DATA_DIR") or "data/raw/olist")
    parser.add_argument("--log-dir", type=Path, default=settings.get("OLIST_INGEST_LOG_DIR") or "logs")
    parser.add_argument("--require-validation", action="store_true", help="Match snapshots to validation hashes.")
    parser.add_argument("--verify-only", action="store_true", help="Verify files without contacting PostgreSQL.")
    args = parser.parse_args()

    timestamp = datetime.now(timezone.utc)
    run_id = f"{timestamp:%Y%m%dT%H%M%SZ}-{uuid4().hex[:12]}"
    report = {
        "run_id": run_id, "started_at": timestamp.isoformat(), "database": WAREHOUSE,
        "phase": "preflight", "database_reachable": None, "files": [],
    }
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    try:
        args.log_dir.mkdir(parents=True, exist_ok=True)
        log_path = args.log_dir / f"olist-ingestion-{run_id}.log"
        handler = logging.FileHandler(log_path, encoding="utf-8")
    except OSError as error:
        logging.error("Cannot open ingestion logs: %s", error)
        return 1
    logger = logging.getLogger("olist.ingestion")
    handler.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
    logger.addHandler(handler)
    try:
        manifest_path = Path(__file__).resolve().parents[2] / "config" / "olist.yaml"
        with manifest_path.open(encoding="utf-8") as stream:
            manifest = yaml.safe_load(stream)
        with TemporaryDirectory(prefix="olist-", dir=args.log_dir) as temporary:
            sources = preflight(args.input, manifest, Path(temporary), report)
            logger.info("Verified %d files with %d source records", len(sources), sum(file.rows for file in sources))
            if args.require_validation:
                reports = Path(settings.get("OLIST_REPORT_DIR") or "data/processed")
                require_validation(sources, reports / "olist_quality.json")
            if not args.verify_only:
                ingest(sources, report)
        report.update(status="verified" if args.verify_only else "committed", phase="complete")
    except (IngestionError, OSError, ValueError, csv.Error, yaml.YAMLError, SQLAlchemyError, psycopg2.Error) as error:
        report.update(status="failed", error=error_details(error))
        if report["phase"] == "connect":
            report["database_reachable"] = False
        logger.error("%s failed: %s", report["phase"], report["error"]["message"])
    report["finished_at"] = datetime.now(timezone.utc).isoformat()
    for item in report["files"]:
        logger.info("%s %s source=%s loaded=%s %s", item["file"], item["status"],
                    item["source_rows"], item["loaded_rows"], item.get("error", ""))
    report_path = log_path.with_suffix(".json")
    try:
        with report_path.open("x", encoding="utf-8") as stream:
            json.dump(report, stream, ensure_ascii=False, indent=2)
            stream.write("\n")
        logger.info("Report: %s", report_path)
    except OSError as error:
        logger.error("Could not write report: %s", error)
        return 1
    finally:
        logger.removeHandler(handler)
        handler.close()
    return int(report["status"] == "failed")


if __name__ == "__main__":
    raise SystemExit(main())
