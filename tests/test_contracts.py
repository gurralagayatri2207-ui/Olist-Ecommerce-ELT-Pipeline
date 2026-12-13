import json
from datetime import date
from pathlib import Path

import pytest
import yaml

from src.loading.__main__ import require_validation
from src.loading.ingestion import IngestionError, preflight
from src.validation.quality import inspect_dataset

DATA = Path(__file__).parent / "fixtures" / "olist"
MANIFEST = yaml.safe_load((DATA.parents[2] / "config/olist.yaml").read_text(encoding="utf-8"))


def test_snapshot_coverage():
    assert inspect_dataset(DATA, MANIFEST, date(2018, 3, 1))["status"] == "passed"
    stale = inspect_dataset(DATA, MANIFEST, date(2018, 3, 2))
    assert stale["status"] == "failed"
    assert stale["tables"]["orders"]["status"] == "stale"


def test_extra_column_is_blocking(tmp_path):
    spec = MANIFEST["sellers"]
    (tmp_path / spec["file"]).write_text(",".join(spec["columns"]) + ",new\ns,01234,C,SP,x\n")
    assert inspect_dataset(tmp_path, {"sellers": spec})["status"] == "failed"


def test_load_is_bound_to_validated_files(tmp_path):
    report = inspect_dataset(DATA, MANIFEST)
    path = tmp_path / "result.json"
    path.write_text(json.dumps(report))
    sources = preflight(DATA, MANIFEST, tmp_path, {"files": []})
    require_validation(sources, path)
    report["tables"]["orders"]["sha256"] = "invalid"
    path.write_text(json.dumps(report))
    with pytest.raises(IngestionError):
        require_validation(sources, path)
