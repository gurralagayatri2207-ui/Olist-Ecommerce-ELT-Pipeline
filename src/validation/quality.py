"""Profile Olist CSVs and check column domains and relational integrity."""
import csv
import hashlib
import logging
import re
from collections import Counter
from datetime import date, datetime
from decimal import Decimal, InvalidOperation
from pathlib import Path
from typing import Any

from src.extraction.csv_files import discover, missing_columns, read_csv

LOGGER = logging.getLogger(__name__)
BOUNDS = {
    "integer": (0, 2_147_483_647),
    "positive": (1, 2_147_483_647),
    "score": (1, 5),
    "money": (0, 9_999_999_999.99),
    "latitude": (-90, 90),
    "longitude": (-180, 180),
}


def parse_value(value: str, kind: str) -> object:
    if kind == "text":
        return value
    if kind == "timestamp":
        if not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}", value):
            raise ValueError("Expected YYYY-MM-DD HH:MM:SS")
        return datetime.fromisoformat(value)
    if kind == "zip":
        if not re.fullmatch(r"[0-9]{5}", value):
            raise ValueError("Expected five postal digits")
        return value
    if kind in {"integer", "positive", "score"}:
        if not re.fullmatch(r"[0-9]+", value):
            raise ValueError("Expected a whole number")
        number = int(value)
    else:
        number = Decimal(value)
    lower, upper = BOUNDS[kind]
    if not lower <= number <= Decimal(str(upper)) or (kind == "money" and number.as_tuple().exponent < -2):
        raise ValueError("Outside the allowed numeric domain")
    return number


def inspect_dataset(
    directory: Path, manifest: dict[str, Any], min_purchase_date: date | None = None
) -> dict[str, Any]:
    files = discover(directory, [spec["file"] for spec in manifest.values()])
    lookup_columns = {table: set() for table in manifest}
    for spec in manifest.values():
        for reference in spec["references"].values():
            table, column = reference.split(".")
            lookup_columns[table].add(column)

    results = {}
    parent_values = {}
    foreign_values = {}
    for table, spec in manifest.items():
        filename = spec["file"]
        if filename not in files:
            results[table] = {"file": filename, "status": "missing", "rows": None}
            LOGGER.warning("Missing %s", filename)
            continue
        try:
            path = files[filename]
            before = path.stat()
            result, parents, foreign = profile(path, spec, lookup_columns[table])
            with path.open("rb") as stream:
                result["sha256"] = hashlib.file_digest(stream, "sha256").hexdigest()
            after = path.stat()
            if (before.st_ino, before.st_size, before.st_mtime_ns) != (after.st_ino, after.st_size, after.st_mtime_ns):
                raise ValueError("CSV changed during validation")
        except (OSError, UnicodeError, csv.Error, ValueError) as exc:
            results[table] = {"file": filename, "status": "unreadable", "rows": None, "error": str(exc)}
            LOGGER.error("%s: %s", filename, exc)
            continue
        if table == "orders" and min_purchase_date and result["status"] == "profiled":
            if (result.get("latest_purchase_date") or "") < min_purchase_date.isoformat():
                result.update(status="stale", error=f"Expected purchases through {min_purchase_date} or later")
        results[table] = {"file": filename, **result}
        parent_values[table] = parents
        foreign_values[table] = foreign
        LOGGER.info("%s: %s rows", filename, result["rows"])

    relationships = []
    for table, spec in manifest.items():
        for column, reference in spec["references"].items():
            parent, parent_column = reference.split(".")
            children = foreign_values.get(table, {}).get(column)
            parents = parent_values.get(parent, {}).get(parent_column)
            checked = children is not None and parents is not None
            relationships.append({
                "from": f"{table}.{column}", "to": reference,
                "status": "checked" if checked else "unavailable",
                "orphan_rows": sum(count for value, count in children.items() if value not in parents)
                if checked else None,
            })

    failed = any(
        item["status"] != "profiled"
        or item["rows"] == 0
        or item["extra_columns"]
        or item["duplicate_keys"]
        or any(item["critical_nulls"].values())
        or any(item["invalid_values"].values())
        for item in results.values()
    ) or any(link["status"] != "checked" or link["orphan_rows"] for link in relationships)
    return {"status": "failed" if failed else "passed", "tables": results, "relationships": relationships}


def profile(path: Path, spec: dict[str, Any], lookup: set[str]) -> tuple[dict, dict, dict]:
    with path.open(encoding="utf-8-sig", newline="") as stream:
        header, records = read_csv(stream)
        missing = missing_columns(header, spec["columns"])
        if missing:
            return {"status": "invalid_schema", "rows": None, "columns": len(header),
                    "missing_columns": missing}, {}, {}

        nulls = dict.fromkeys(header, 0)
        invalid = dict.fromkeys(header, 0)
        types = {column: Counter() for column in header}
        unique_rows = set()
        unique_keys = set()
        parents = {column: set() for column in lookup}
        foreign = {column: Counter() for column in spec["references"]}
        latest = None
        row_count = duplicate_rows = duplicate_keys = 0

        for _, row in records:
            row_count += 1
            signature = tuple(row.values())
            duplicate_rows += signature in unique_rows
            unique_rows.add(signature)
            parsed = {}
            for column, value in row.items():
                if not value.strip():
                    nulls[column] += 1
                    continue
                kind = spec["columns"].get(column, {}).get("type", "text")
                try:
                    parsed[column] = parse_value(value, kind)
                except (ValueError, InvalidOperation):
                    invalid[column] += 1
                    types[column]["invalid_text"] += 1
                    continue
                types[column][type(parsed[column]).__name__] += 1

            purchased = parsed.get("order_purchase_timestamp")
            if purchased and (latest is None or purchased > latest):
                latest = purchased
            key_columns = spec["key"]
            if key_columns and all(column in parsed for column in key_columns):
                key = tuple(parsed[column] for column in key_columns)
                duplicate_keys += key in unique_keys
                unique_keys.add(key)
            for column, values in parents.items():
                if column in parsed:
                    values.add(parsed[column])
            for column, counts in foreign.items():
                if column in parsed:
                    counts[parsed[column]] += 1

    return {
        "status": "profiled",
        "rows": row_count,
        "latest_purchase_date": latest.date().isoformat() if latest else None,
        "columns": len(header),
        "data_types": {column: dict(counts) for column, counts in types.items()},
        "nulls": nulls,
        "critical_nulls": {column: nulls[column] for column, rule in spec["columns"].items()
                           if rule["critical"]},
        "invalid_values": invalid,
        "duplicate_rows": duplicate_rows,
        "key_columns": spec["key"],
        "duplicate_keys": duplicate_keys if spec["key"] else None,
        "extra_columns": sorted(set(header) - spec["columns"].keys()),
    }, parents, foreign
