import csv
import io
import json
import subprocess
import sys
from pathlib import Path

import pytest
import yaml

from src.extraction.csv_files import discover, read_csv
from src.validation.quality import inspect_dataset, parse_value

ROOT = Path(__file__).resolve().parents[1]


@pytest.fixture
def samples(tmp_path):
    manifest = {
        "orders": {"file": "orders.csv", "key": ["order_id"], "references": {},
                   "columns": {"order_id": {"type": "text", "critical": True}}},
        "payments": {"file": "payments.csv", "key": ["order_id", "sequence"],
                     "references": {"order_id": "orders.order_id"},
                     "columns": {"order_id": {"type": "text", "critical": True},
                                 "sequence": {"type": "positive", "critical": True},
                                 "amount": {"type": "money", "critical": True}}},
    }
    (tmp_path / "orders.csv").write_text("order_id\na\nb\n", encoding="utf-8")
    (tmp_path / "payments.csv").write_text("order_id,sequence,amount\na,1,2.00\na,2,3.00\n", encoding="utf-8")
    return tmp_path, manifest


def test_discovery(samples):
    directory, _ = samples
    (directory / "directory.csv").mkdir()
    assert discover(directory, ["orders.csv", "absent.csv", "directory.csv"]) == {
        "orders.csv": directory / "orders.csv"
    }


def test_parse_quoted_and_multiline_records():
    header, records = read_csv(io.StringIO('id,notes\n01,"a,b\nc"\n', newline=""))
    assert header == ["id", "notes"]
    assert list(records) == [(3, {"id": "01", "notes": "a,b\nc"})]


@pytest.mark.parametrize("body", ["", "id,id\n1,2\n", "id,\n1,2\n"])
def test_invalid_header(body):
    with pytest.raises(ValueError):
        read_csv(io.StringIO(body))


def test_bad_quote():
    _, rows = read_csv(io.StringIO('id\n"unfinished'))
    with pytest.raises(csv.Error):
        list(rows)


def test_multi_payment_orders_pass(samples):
    report = inspect_dataset(*samples)
    assert report["status"] == "passed"
    assert report["tables"]["payments"]["duplicate_keys"] == 0
    assert report["tables"]["payments"]["data_types"]["amount"] == {"Decimal": 2}
    assert report["relationships"][0]["orphan_rows"] == 0


def test_schema_failure_skips_unavailable_relationship(samples):
    directory, manifest = samples
    (directory / "orders.csv").write_text("wrong\na\n", encoding="utf-8")
    report = inspect_dataset(directory, manifest)
    assert report["tables"]["orders"]["missing_columns"] == ["order_id"]
    assert report["relationships"][0]["status"] == "unavailable"
    assert report["status"] == "failed"


def test_duplicate_null_invalid_and_orphan_counts(samples):
    directory, manifest = samples
    (directory / "payments.csv").write_text(
        "order_id,sequence,amount\na,1,2.00\na,01,3.00\na,1,2.00\n,3, \nc,1,-3\nc,2,5\n",
        encoding="utf-8",
    )
    report = inspect_dataset(directory, manifest)
    payments = report["tables"]["payments"]
    assert payments["duplicate_rows"] == 1
    assert payments["duplicate_keys"] == 2
    assert payments["critical_nulls"] == {"order_id": 1, "sequence": 0, "amount": 1}
    assert payments["invalid_values"]["amount"] == 1
    assert report["relationships"][0]["orphan_rows"] == 2
    assert report["status"] == "failed"


@pytest.mark.parametrize("value,kind", [
    ("2018-02-30 12:00:00", "timestamp"), ("2018-04-05", "timestamp"),
    ("2.5", "positive"), ("2147483648", "integer"), ("6", "score"),
    ("-1", "integer"), ("NaN", "money"), ("Infinity", "money"),
    ("1.001", "money"), ("90.1", "latitude"), ("-181", "longitude"), ("1234", "zip"),
])
def test_invalid_type_domains(value, kind):
    from decimal import InvalidOperation

    with pytest.raises((ValueError, InvalidOperation)):
        parse_value(value, kind)


@pytest.mark.parametrize("body,status", [
    (None, "missing"), (b"order_id\n\xff", "unreadable"),
    (b"order_id\na,extra\n", "unreadable"),
])
def test_file_error_is_reported(samples, body, status):
    directory, manifest = samples
    source = directory / "orders.csv"
    if body is None:
        source.unlink()
    else:
        source.write_bytes(body)
    result = inspect_dataset(directory, manifest)
    assert result["tables"]["orders"]["status"] == status
    assert result["tables"]["orders"]["rows"] is None
    assert result["tables"]["payments"]["rows"] == 2


def test_cli_writes_both_reports(samples, monkeypatch):
    # This minimal custom manifest has no purchase timestamp.
    monkeypatch.setenv("OLIST_MIN_PURCHASE_DATE", "")
    directory, manifest = samples
    config = directory / "config.yml"
    config.write_text(yaml.safe_dump(manifest), encoding="utf-8")
    output = directory / "report"
    process = subprocess.run(
        [sys.executable, "-m", "src.validation", "--config", str(config),
         "--input", str(directory), "--output", str(output)],
        cwd=ROOT, check=False, capture_output=True,
    )
    assert process.returncode == 0, process.stderr.decode(errors="replace")
    assert json.loads((output / "olist_quality.json").read_text(encoding="utf-8"))["status"] == "passed"
    assert "payments.csv" in (output / "olist_quality.md").read_text(encoding="utf-8")
