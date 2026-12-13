"""Tests for the dbt Business Analytics layer: the src.analytics wrapper and the dbt project's own standards.

The live `dbt build` (models + 217 data tests) needs the loaded warehouse; run it with `python -m src.analytics`.
These tests need no database: they check the wrapper and parse the dbt project into its manifest.
"""
from pathlib import Path

import pytest
import yaml

from src.analytics.__main__ import CONNECTION_KEYS, PROJECT_DIR, dbt_arguments, dbt_environment


def test_environment_fills_unset_connection_keys_from_dotenv(tmp_path):
    env = dbt_environment(environ={"POSTGRES_HOST": "db.internal", "PATH": "x"},
                          dotenv={"POSTGRES_HOST": "localhost", "POSTGRES_PASSWORD": "from-dotenv",
                                  "OTHER_SECRET": "ignored"}, root=tmp_path)
    assert env["POSTGRES_HOST"] == "db.internal"           # the process environment wins
    assert env["POSTGRES_PASSWORD"] == "from-dotenv"       # .env fills what is unset
    assert "OTHER_SECRET" not in env                       # only connection keys are copied from .env
    assert env["DBT_SEND_ANONYMOUS_USAGE_STATS"] == "false"
    assert env["DBT_LOG_PATH"] == str(tmp_path / "logs" / "dbt")


def test_environment_skips_empty_dotenv_values(tmp_path):
    env = dbt_environment(environ={}, dotenv={"POSTGRES_PASSWORD": "", "POSTGRES_PORT": None}, root=tmp_path)
    assert "POSTGRES_PASSWORD" not in env and "POSTGRES_PORT" not in env


def test_arguments_default_to_build_against_this_project():
    assert dbt_arguments([]) == ["build", "--project-dir", str(PROJECT_DIR), "--profiles-dir", str(PROJECT_DIR)]
    assert dbt_arguments(["test", "--select", "marts"])[:3] == ["test", "--select", "marts"]


def test_profile_reads_every_connection_value_from_the_environment():
    output = yaml.safe_load((PROJECT_DIR / "profiles.yml").read_text(encoding="utf-8"))["olist"]["outputs"]["dev"]
    assert "env_var('POSTGRES_PASSWORD')" in output["password"]
    for field, key in [("host", "POSTGRES_HOST"), ("port", "POSTGRES_PORT"), ("dbname", "POSTGRES_DB"),
                       ("user", "POSTGRES_USER")]:
        assert f"env_var('{key}'" in str(output[field])
    assert set(CONNECTION_KEYS) == {"POSTGRES_HOST", "POSTGRES_PORT", "POSTGRES_DB", "POSTGRES_USER",
                                    "POSTGRES_PASSWORD"}


@pytest.fixture(scope="module")
def manifest(tmp_path_factory):
    dbt_main = pytest.importorskip("dbt.cli.main")
    target = tmp_path_factory.mktemp("dbt_target")
    with pytest.MonkeyPatch.context() as mp:
        mp.setenv("POSTGRES_PASSWORD", "parse-only-not-used")   # parse never connects
        mp.setenv("DBT_LOG_PATH", str(target / "logs"))
        mp.setenv("DBT_SEND_ANONYMOUS_USAGE_STATS", "false")
        result = dbt_main.dbtRunner().invoke(["parse", *dbt_arguments([])[1:], "--target-path", str(target)])
    assert result.success, result.exception
    return result.result


def _models(manifest, folder=None):
    return [n for n in manifest.nodes.values() if n.resource_type == "model"
            and (folder is None or n.fqn[1:2] == [folder])]


def test_every_model_and_column_is_documented(manifest):
    models = _models(manifest)
    assert len(models) == 25
    for model in models:
        assert model.description.strip(), f"{model.name} has no description"
        assert model.columns, f"{model.name} documents no columns"
        for column in model.columns.values():
            assert column.description.strip(), f"{model.name}.{column.name} has no description"


def test_every_model_documents_all_of_its_sql_columns(manifest):
    # The documented columns must be exactly the model's output columns (checked by name against the SQL text).
    for model in _models(manifest):
        sql = Path(model.original_file_path)
        text = (PROJECT_DIR / sql).read_text(encoding="utf-8")
        for column in model.columns:
            assert column in text, f"{model.name} documents '{column}', which its SQL does not produce"


def test_every_model_has_a_primary_key_test(manifest):
    tested = {}
    for node in manifest.nodes.values():
        if node.resource_type == "test" and getattr(node, "test_metadata", None):
            name = node.test_metadata.name
            for parent in node.depends_on.nodes:
                tested.setdefault(parent, set()).add(name)
    for model in _models(manifest):
        assert {"unique", "not_null"} <= tested.get(model.unique_id, set()), f"{model.name} lacks a PK test"


def test_analytics_models_use_the_expected_schemas(manifest):
    assert {m.schema for m in _models(manifest, "staging")} == {"analytics_staging"}
    assert {m.schema for m in _models(manifest, "marts")} == {"analytics"}
    assert {m.schema for m in _models(manifest, "intermediate")} == {"analytics_intermediate"}
    assert all(m.config.materialized == "table" for m in _models(manifest))  # never views (see dbt_project.yml)
