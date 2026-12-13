"""Generate machine-readable and Markdown quality reports."""
import argparse
import json
import logging
import os
from datetime import date
from pathlib import Path
from typing import Any

import yaml
from dotenv import dotenv_values

from src.validation.quality import inspect_dataset


def markdown(report: dict[str, Any]) -> str:
    lines = [
        "# Olist data quality", "", f"**Result:** {report['status']}", "",
        "| File | Status | Rows | Columns | Null cells | Critical nulls | Invalid cells | Duplicate rows | Duplicate keys |",
        "|---|---|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for item in report["tables"].values():
        values = [item["file"], item["status"], item["rows"], item.get("columns")]
        values.extend(sum(item[key].values()) if key in item else None
                      for key in ("nulls", "critical_nulls", "invalid_values"))
        values.extend(item.get(key) for key in ("duplicate_rows", "duplicate_keys"))
        lines.append("| " + " | ".join("—" if value is None else str(value) for value in values) + " |")
    findings = []
    for item in report["tables"].values():
        issues = [str(item[key]) for key in ("error", "missing_columns", "extra_columns") if item.get(key)]
        issues.extend(f"{column} ({count:,} {label})"
                      for key, label in (("critical_nulls", "critical nulls"), ("invalid_values", "invalid"))
                      for column, count in item.get(key, {}).items() if count)
        if issues:
            findings.append(f"- **{item['file']}** — " + ", ".join(issues).replace("\n", " "))
    if findings:
        lines.extend(["", "## Column findings", "", *findings])
    lines.extend(["", "## Relationships", "", "| Child | Parent | Result | Orphan rows |", "|---|---|---|---:|"])
    for link in report["relationships"]:
        count = link["orphan_rows"]
        lines.append(f"| {link['from']} | {link['to']} | {link['status']} | {count if count is not None else '—'} |")
    return "\n".join(lines) + "\n"


def main() -> int:
    local = dotenv_values(".env")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=os.getenv("OLIST_DATA_DIR") or local.get("OLIST_DATA_DIR") or "data/raw/olist")
    parser.add_argument("--output", type=Path, default=os.getenv("OLIST_REPORT_DIR") or local.get("OLIST_REPORT_DIR") or "data/processed")
    parser.add_argument("--config", type=Path, default="config/olist.yaml")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    try:
        with args.config.open(encoding="utf-8") as source:
            manifest = yaml.safe_load(source)
        floor = os.getenv("OLIST_MIN_PURCHASE_DATE", local.get("OLIST_MIN_PURCHASE_DATE"))
        report = inspect_dataset(args.input, manifest, date.fromisoformat(floor) if floor else None)
        args.output.mkdir(parents=True, exist_ok=True)
        (args.output / "olist_quality.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        (args.output / "olist_quality.md").write_text(markdown(report), encoding="utf-8")
    except (OSError, ValueError, KeyError, TypeError, AttributeError, yaml.YAMLError) as exc:
        logging.error("Validation could not run: %s", exc)
        return 2
    return int(report["status"] != "passed")


if __name__ == "__main__":
    raise SystemExit(main())
