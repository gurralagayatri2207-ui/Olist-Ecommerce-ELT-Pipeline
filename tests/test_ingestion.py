import hashlib
import json
import os
import subprocess
import sys
from contextlib import contextmanager
from pathlib import Path
from unittest.mock import MagicMock, Mock, call

import pytest
import yaml
from sqlalchemy.exc import OperationalError

from src.loading import ingestion

ROOT = Path(__file__).resolve().parents[1]


def source_fixture(tmp_path, data=b'zip,value\r\n01234,"line 1\r\nline 2"\r\n01234,\r\n'):
    original = tmp_path / "sample.csv"
    original.write_bytes(data)
    directory = tmp_path / "snapshot"
    directory.mkdir()
    return original, directory


def test_snapshot_preserves_bytes_and_counts_logical_records(tmp_path):
    original, directory = source_fixture(tmp_path)
    data = original.read_bytes()
    source = ingestion.snapshot_source("example", original, {"zip", "value"}, directory)
    assert source.rows == 2
    assert source.digest == hashlib.sha256(data).hexdigest()
    assert source.size == len(data)
    assert source.columns == ("zip", "value")

    # Subsequent reads use the verified snapshot even if the original changes.
    original.write_bytes(b"changed")
    assert source.snapshot.read_bytes() == data


@pytest.mark.parametrize("data,match", [
    (b"zip,unexpected\n01,2\n", "Header mismatch"),
    (b"zip,value\n", "no data records"),
    (b"zip,value\n01\n", "wrong number of fields"),
    (b"zip,value\n01,\xff\n", "invalid start byte"),
])
def test_invalid_snapshot(tmp_path, data, match):
    original, directory = source_fixture(tmp_path, data)
    with pytest.raises((ingestion.IngestionError, ValueError), match=match):
        ingestion.snapshot_source("example", original, {"zip", "value"}, directory)


def test_preflight_reports_all_files_and_rejects_partial_input(tmp_path):
    original, directory = source_fixture(tmp_path)
    manifest = {
        "missing": {"file": "missing.csv", "columns": {"key": {}}},
        "example": {"file": original.name, "columns": {"zip": {}, "value": {}}},
    }
    report = {"files": []}
    with pytest.raises(ingestion.IngestionError, match="Source verification failed"):
        ingestion.preflight(tmp_path, manifest, directory, report)
    assert [file["status"] for file in report["files"]] == ["source_error", "verified"]
    assert report["files"][1]["source_rows"] == 2


def test_existing_version_is_reconciled_without_copy_or_insert(tmp_path):
    original, directory = source_fixture(tmp_path)
    source = ingestion.snapshot_source("example", original, {"zip", "value"}, directory)
    cursor = Mock()
    cursor.fetchone.side_effect = [(2, source.size), (2, 1, 2)]
    assert ingestion.load_source(cursor, source) == ("already_loaded", 2)
    cursor.copy_expert.assert_not_called()
    assert cursor.execute.call_count == 2


def test_existing_version_with_count_mismatch_fails(tmp_path):
    original, directory = source_fixture(tmp_path)
    source = ingestion.snapshot_source("example", original, {"zip", "value"}, directory)
    cursor = Mock()
    cursor.fetchone.side_effect = [(2, source.size), (1, 1, 1)]
    with pytest.raises(ingestion.IngestionError, match="expected 2 contiguous records"):
        ingestion.load_source(cursor, source)
    cursor.copy_expert.assert_not_called()


def test_new_version_streams_original_values_and_reconciles(tmp_path):
    original, directory = source_fixture(tmp_path)
    source = ingestion.snapshot_source("example", original, {"zip", "value"}, directory)
    cursor = Mock(rowcount=2)
    cursor.fetchone.side_effect = [None, (2, 1, 2)]
    copied = []
    cursor.copy_expert.side_effect = lambda query, stream, **options: copied.append(stream.read())

    assert ingestion.load_source(cursor, source) == ("loaded", 2)
    assert copied == [original.read_bytes()]
    assert cursor.execute.call_count == 5


def test_copy_count_mismatch_stops_before_any_permanent_insert(tmp_path):
    original, directory = source_fixture(tmp_path)
    source = ingestion.snapshot_source("example", original, {"zip", "value"}, directory)
    cursor = Mock(rowcount=1)
    cursor.fetchone.return_value = None
    with pytest.raises(ingestion.IngestionError, match="COPY read 1 records"):
        ingestion.load_source(cursor, source)
    assert cursor.execute.call_count == 2


@pytest.mark.parametrize("fail_commit", [False, True])
def test_reports_loaded_only_after_transaction_commit(tmp_path, monkeypatch, fail_commit):
    original, directory = source_fixture(tmp_path)
    source = ingestion.snapshot_source("example", original, {"zip", "value"}, directory)
    engine = Mock()
    calls = Mock()

    @contextmanager
    def transaction():
        yield Mock()
        calls.commit()
        if fail_commit:
            raise ingestion.IngestionError("commit failed")

    engine.begin.side_effect = transaction
    monkeypatch.setattr(ingestion, "create_postgres_engine", Mock(return_value=engine))
    monkeypatch.setattr(ingestion, "ensure_database", calls.connect)
    calls.load.return_value = ("loaded", 2)
    monkeypatch.setattr(ingestion, "load_source", calls.load)
    report = {"files": [{"status": "verified", "loaded_rows": None}]}
    if fail_commit:
        with pytest.raises(ingestion.IngestionError, match="commit failed"):
            ingestion.ingest([source], report)
        assert report["files"] == [{"status": "verified", "loaded_rows": None}]
    else:
        ingestion.ingest([source], report)
        assert report["files"] == [{"status": "loaded", "loaded_rows": 2}]
    assert [event[0] for event in calls.mock_calls] == ["connect", "load", "commit"]
    engine.dispose.assert_called_once()


def test_database_bootstrap_uses_autocommit_and_rechecks(monkeypatch):
    target = Mock()
    missing_database = OperationalError(None, None, RuntimeError("connection failed"))
    target.connect.side_effect = [missing_database, MagicMock()]
    maintenance = MagicMock()
    connection = maintenance.connect.return_value.execution_options.return_value.__enter__.return_value
    cursor = connection.connection.driver_connection.cursor.return_value
    cursor.fetchone.return_value = None
    factory = Mock(return_value=maintenance)
    monkeypatch.setattr(ingestion, "create_postgres_engine", factory)

    ingestion.ensure_database(target)

    factory.assert_called_once_with(database="postgres")
    assert maintenance.connect.return_value.execution_options.call_args == call(isolation_level="AUTOCOMMIT")
    assert cursor.execute.call_count == 2
    assert target.connect.call_count == 2
    maintenance.dispose.assert_called_once()


def test_cli_writes_source_errors_without_asking_for_credentials(tmp_path):
    process = subprocess.run(
        [sys.executable, "-m", "src.loading", "--verify-only",
         "--input", str(tmp_path), "--log-dir", str(tmp_path)],
        cwd=ROOT, capture_output=True, check=False,
    )
    assert process.returncode == 1, process.stderr.decode(errors="replace")
    report = json.loads(next(tmp_path.glob("*.json")).read_text(encoding="utf-8"))
    manifest = yaml.safe_load((ROOT / "config" / "olist.yaml").read_text(encoding="utf-8"))
    assert len(report["files"]) == len(manifest) == 9
    assert {item["status"] for item in report["files"]} == {"source_error"}
    assert report["database_reachable"] is None
    assert next(tmp_path.glob("*.log")).is_file()


@pytest.mark.skipif(not os.environ.get("OLIST_TEST_POSTGRES_DB"), reason="Set OLIST_TEST_POSTGRES_DB to an empty scratch database")
def test_postgres_preserves_empty_fields_duplicates_and_rollback(tmp_path):
    engine = ingestion.create_postgres_engine(database=os.environ["OLIST_TEST_POSTGRES_DB"])
    original = tmp_path / "olist_geolocation_dataset.csv"
    original.write_bytes(
        b"geolocation_zip_code_prefix,geolocation_lat,geolocation_lng,geolocation_city,geolocation_state\n"
        b'01234,-10.1,20.2," padded, city ",\n'
        b'01234,-10.1,20.2," padded, city ",\n'
    )
    directory = tmp_path / "snapshot"
    directory.mkdir()
    source = ingestion.snapshot_source("geolocation", original, {
        "geolocation_zip_code_prefix", "geolocation_lat", "geolocation_lng",
        "geolocation_city", "geolocation_state",
    }, directory)
    try:
        with engine.connect() as connection:
            transaction = connection.begin()
            try:
                assert connection.exec_driver_sql("SELECT to_regnamespace('raw')").scalar_one() is None
                with connection.connection.driver_connection.cursor() as cursor:
                    cursor.execute(ingestion.RAW_DDL.read_text(encoding="utf-8"))
                    assert ingestion.load_source(cursor, source) == ("loaded", 2)
                    assert ingestion.load_source(cursor, source) == ("already_loaded", 2)
                    cursor.execute("""
                        SELECT geolocation_zip_code_prefix, geolocation_city, geolocation_state
                        FROM raw.geolocation ORDER BY _source_record
                    """)
                    assert cursor.fetchall() == [("01234", " padded, city ", "")] * 2
                    validation = (ROOT / "sql" / "003_validate_raw_olist.sql").read_text(encoding="utf-8")
                    cursor.execute(validation)
                    counts = {row[0]: row[2:5] for row in cursor.fetchall()}
                    assert counts[source.name] == (2, 2, True)
                    assert counts["olist_orders_dataset.csv"] == (None, 0, False)
                    cursor.execute("""
                        INSERT INTO raw.olist_ingested_files (source_file,source_sha256,source_rows,source_bytes,loaded_at)
                        VALUES (%s, repeat('a',64), 1, 1, clock_timestamp())
                    """, (source.name,))
                    ingestion.activate_source(cursor, source)
                    cursor.execute("""SELECT source_sha256 FROM raw.olist_ingested_files
                                      ORDER BY coalesce(activated_at, loaded_at) DESC LIMIT 1""")
                    assert cursor.fetchone()[0] == source.digest
            finally:
                transaction.rollback()
            assert connection.exec_driver_sql("SELECT to_regnamespace('raw')").scalar_one() is None
    finally:
        engine.dispose()
