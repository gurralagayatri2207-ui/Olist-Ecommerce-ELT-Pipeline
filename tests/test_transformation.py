import json
import os
import shutil
from contextlib import closing
from hashlib import sha256
from pathlib import Path

import pytest

from src.transformation import runner
from src.transformation.__main__ import quality_markdown

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data" / "raw" / "olist"


# ---------- parse_blocks ----------

def test_parse_blocks_splits_setup_models_and_checks():
    blocks = runner.parse_blocks(
        "-- header comment\nCREATE SCHEMA s;\n"
        "-- model: s.a\nCREATE TABLE s.a AS SELECT 1;\n"
        "-- check: a_not_empty | error | a has rows\nSELECT 0;\n"
        "-- check: soft | warn | informational\nSELECT 1;\n", "x.sql")
    assert [(b.kind, b.name, b.severity) for b in blocks] == [
        ("setup", "x.sql:setup", None), ("model", "s.a", None),
        ("check", "a_not_empty", "error"), ("check", "soft", "warn")]
    assert blocks[2].description == "a has rows"
    assert blocks[1].sql == "CREATE TABLE s.a AS SELECT 1;"


def test_parse_blocks_skips_comment_only_setup():
    blocks = runner.parse_blocks("-- just a comment\n\n-- model: s.a\nSELECT 1;\n")
    assert [b.kind for b in blocks] == ["model"]


@pytest.mark.parametrize("text, match", [
    ("-- model: NoSchema\nSELECT 1;", "schema.table"),
    ("-- model: s.a; DROP TABLE x\nSELECT 1;", "schema.table"),
    ("-- check: c | fatal | d\nSELECT 0;", "check header"),
    ("-- check: c | error\nSELECT 0;", "check header"),
    ("-- check: c | error |   \nSELECT 0;", "check header"),
    ("-- model: s.a\nSELECT 1;\n-- model: s.a\nSELECT 2;", "duplicate"),
    ("-- model: s.a\n-- only a comment\n-- model: s.b\nSELECT 1;", "no SQL"),
])
def test_parse_blocks_rejects_malformed_markers(text, match):
    with pytest.raises(ValueError, match=match):
        runner.parse_blocks(text)


def test_project_sql_files_are_well_formed():
    models = [b for f in runner.MODEL_FILES for b in runner.load_blocks(f) if b.kind == "model"]
    names = [b.name for b in models]
    assert len(names) == len(set(names)), "a model is defined twice"
    assert {n.split(".")[0] for n in names} == {"staging", "intermediate", "mart"}
    for required in ("mart.fct_orders", "mart.fct_order_items", "mart.dim_customers", "mart.dim_products",
                     "mart.dim_sellers", "mart.dim_date", "mart.agg_monthly_sales", "mart.customer_rfm"):
        assert required in names
    # Layer order: every staging model is built before intermediate, intermediate before mart.
    layers = [n.split(".")[0] for n in names]
    assert layers == sorted(layers, key=["staging", "intermediate", "mart"].index)

    checks = [b for b in runner.load_blocks(runner.CHECK_FILE) if b.kind == "check"]
    assert len(checks) == len({c.name for c in checks})
    assert sum(c.severity == "error" for c in checks) >= 20
    assert all(c.description for c in checks)


# ---------- verify_raw ----------

class FakeCursor:
    """Returns queued results in order; records executed SQL."""

    def __init__(self, *results):
        self.results = list(results)
        self.executed = []
        self._current = None

    def execute(self, sql, params=None):
        self.executed.append((sql, params))
        self._current = self.results.pop(0) if self.results else None

    def fetchone(self):
        return self._current

    def fetchall(self):
        return self._current


def reconcile_rows(*overrides):
    rows = {name: (name, sha256(name.encode()).hexdigest(), 10, 10, True, 1)
            for name in ("a.csv", "b.csv")}
    for row in overrides:
        rows[row[0]] = row
    return list(rows.values())


def test_verify_raw_requires_raw_schema():
    with pytest.raises(runner.TransformationError, match="RAW is empty"):
        runner.verify_raw(FakeCursor((False,)))


def test_verify_raw_reports_missing_and_unreconciled_files():
    rows = reconcile_rows(("a.csv", None, None, 0, False, None), ("b.csv", "f" * 64, 10, 9, False, 1))
    with pytest.raises(runner.TransformationError) as error:
        runner.verify_raw(FakeCursor((True,), rows))
    assert "a.csv is not loaded" in str(error.value)
    assert "b.csv (ffffffffffff) does not reconcile" in str(error.value)


def test_verify_raw_fingerprint_tracks_the_newest_version():
    base = runner.verify_raw(FakeCursor((True,), reconcile_rows()))
    assert base == runner.verify_raw(FakeCursor((True,), list(reversed(reconcile_rows()))))
    newer = reconcile_rows() + [("a.csv", "e" * 64, 12, 12, True, 2)]
    assert runner.verify_raw(FakeCursor((True,), newer)) != base
    older = reconcile_rows() + [("a.csv", "e" * 64, 12, 12, True, 0)]
    assert runner.verify_raw(FakeCursor((True,), older)) == base


# ---------- reporting ----------

def test_run_summary_and_markdown_report():
    summary = runner.RunSummary("run-1", status="failed")
    summary.models.append({"model": "mart.fct_orders", "rows": 99441, "seconds": 1.5})
    summary.checks += [runner.CheckResult("a", "error", 2, "broken"), runner.CheckResult("b", "warn", 3, "known"),
                       runner.CheckResult("c", "error", 0, "fine")]
    assert [c.name for c in summary.failed_errors] == ["a"]
    assert [c.name for c in summary.warnings] == ["b"]
    data = json.loads(json.dumps(summary.to_dict()))
    assert data["checks"][2]["passed"] is True
    report = quality_markdown(summary)
    assert "| mart.fct_orders | 99,441 | 1.5 |" in report
    assert "| a | error | FAIL | 2 | broken |" in report
    assert "| b | warn | warn | 3 | known |" in report
    assert "| c | error | pass | 0 | fine |" in report


# ---------- live PostgreSQL: real Olist subset through loader + transformation ----------

def olist_subset(target: Path, orders: int = 400):
    """Write a referentially complete subset of the REAL Olist CSVs; return expected values computed in pandas."""
    import pandas as pd

    def read(name):
        return pd.read_csv(DATA / name, dtype=str, keep_default_na=False)

    all_orders = read("olist_orders_dataset.csv")
    chosen = pd.concat([
        all_orders[all_orders.order_status == "delivered"].head(orders),
        all_orders[all_orders.order_status.isin(["canceled", "unavailable"])].head(20),
    ]).drop_duplicates("order_id")
    ids = set(chosen.order_id)
    items = read("olist_order_items_dataset.csv").query("order_id in @ids")
    payments = read("olist_order_payments_dataset.csv").query("order_id in @ids")
    reviews = read("olist_order_reviews_dataset.csv").query("order_id in @ids")
    customers = read("olist_customers_dataset.csv").query("customer_id in @chosen.customer_id")
    products = read("olist_products_dataset.csv").query("product_id in @items.product_id")
    sellers = read("olist_sellers_dataset.csv").query("seller_id in @items.seller_id")
    zips = set(customers.customer_zip_code_prefix) | set(sellers.seller_zip_code_prefix)
    geolocation = read("olist_geolocation_dataset.csv").query("geolocation_zip_code_prefix in @zips")
    frames = {"olist_orders_dataset.csv": chosen, "olist_order_items_dataset.csv": items,
              "olist_order_payments_dataset.csv": payments, "olist_order_reviews_dataset.csv": reviews,
              "olist_customers_dataset.csv": customers, "olist_products_dataset.csv": products,
              "olist_sellers_dataset.csv": sellers, "olist_geolocation_dataset.csv": geolocation}
    for name, frame in frames.items():
        frame.to_csv(target / name, index=False)
    shutil.copy(DATA / "product_category_name_translation.csv", target)

    value = items.price.astype(float).sum() + items.freight_value.astype(float).sum()
    return {"orders": len(chosen), "items": len(items), "order_value": round(value, 2),
            "unique_customers": customers.customer_unique_id.nunique(), "reviews": len(reviews)}


@pytest.mark.skipif(not os.environ.get("OLIST_TEST_POSTGRES_DB"), reason="Set OLIST_TEST_POSTGRES_DB to an empty scratch database")
@pytest.mark.skipif(not (DATA / "olist_orders_dataset.csv").is_file(), reason="Olist CSVs are not in data/raw/olist")
def test_postgres_builds_marts_from_real_olist_subset_and_rolls_back_on_error(tmp_path):
    import yaml
    from src.loading import ingestion

    source_dir, snapshots = tmp_path / "olist", tmp_path / "snapshots"
    source_dir.mkdir()
    snapshots.mkdir()
    expected = olist_subset(source_dir)
    manifest = yaml.safe_load((ROOT / "config" / "olist.yaml").read_text(encoding="utf-8"))
    sources = ingestion.preflight(source_dir, manifest, snapshots, {"files": []})

    # A check directory identical to the project's plus one failing error check.
    broken_sql = tmp_path / "sql"
    shutil.copytree(ROOT / "sql", broken_sql)
    with (broken_sql / runner.CHECK_FILE).open("a", encoding="utf-8") as stream:
        stream.write("\n-- check: deliberately_failing | error | test-only failure\nSELECT 1;\n")

    engine = ingestion.create_postgres_engine(database=os.environ["OLIST_TEST_POSTGRES_DB"])
    try:
        with engine.connect() as connection:
            transaction = connection.begin()
            try:
                assert connection.exec_driver_sql("SELECT to_regnamespace('mart')").scalar_one() is None
                with closing(connection.connection.driver_connection.cursor()) as cursor:
                    cursor.execute(ingestion.RAW_DDL.read_text(encoding="utf-8"))
                    for source in sources:
                        assert ingestion.load_source(cursor, source)[0] == "loaded"

                    first = runner.run(cursor, "test-run-1")
                    assert first.status == "succeeded"
                    assert not first.failed_errors
                    rows = {m["model"]: m["rows"] for m in first.models}
                    assert rows["staging.orders"] == rows["mart.fct_orders"] == expected["orders"]
                    assert rows["mart.fct_order_items"] == expected["items"]
                    assert rows["mart.dim_customers"] == expected["unique_customers"]
                    assert rows["staging.order_reviews"] == expected["reviews"]
                    cursor.execute("SELECT round(sum(order_value), 2) FROM mart.fct_orders")
                    assert float(cursor.fetchone()[0]) == pytest.approx(expected["order_value"], abs=0.01)

                    verified = runner.run(cursor, "test-run-2")
                    assert verified.status == "skipped"
                    assert verified.checks == first.checks
                    cursor.execute("DROP TABLE mart.agg_payment_mix")
                    assert runner.run(cursor, "repair").status == "succeeded"

                    cursor.execute("SAVEPOINT before_broken")
                    summary = runner.RunSummary("test-run-3", full_refresh=True)
                    with pytest.raises(runner.TransformationError, match="deliberately_failing"):
                        runner.run(cursor, "test-run-3", sql_dir=broken_sql, summary=summary)
                    assert [c.name for c in summary.failed_errors] == ["deliberately_failing"]
                    cursor.execute("ROLLBACK TO SAVEPOINT before_broken")
                    cursor.execute("SELECT count(*) FROM mart.fct_orders")
                    assert cursor.fetchone()[0] == expected["orders"]  # previous build intact

                    runner.record_failure(cursor, summary, "test failure", None)
                    cursor.execute("""SELECT status, (SELECT count(*) FROM audit.dq_results d WHERE d.run_id = r.run_id)
                                      FROM audit.pipeline_runs r WHERE run_id = 'test-run-3'""")
                    assert cursor.fetchone() == ("failed", len(summary.checks))
            finally:
                transaction.rollback()
            assert connection.exec_driver_sql("SELECT to_regnamespace('mart')").scalar_one() is None
    finally:
        engine.dispose()
