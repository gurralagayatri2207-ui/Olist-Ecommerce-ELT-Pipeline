"""Airflow 3 workers use a separate pipeline environment installed at OLIST_ROOT/.venv."""
import logging
from datetime import datetime, timedelta, timezone

from airflow.providers.standard.operators.bash import BashOperator
from airflow.sdk import DAG


def report_failure(context):
    ti = context["task_instance"]
    logging.error("Olist failed after retries. Run %s task %s", ti.run_id, ti.task_id)


with DAG(
    "olist_elt",
    start_date=datetime(2025, 1, 1, tzinfo=timezone.utc),
    schedule="@daily",
    catchup=False,
    max_active_runs=1,
    default_args={
        "retries": 2,
        "retry_delay": timedelta(minutes=5),
        "retry_exponential_backoff": True,
        "execution_timeout": timedelta(minutes=45),
        "on_failure_callback": report_failure,
    },
) as dag:
    previous = None
    for name, module in [
        ("validate", "src.validation"),
        ("ingest", "src.loading --require-validation"),
        ("warehouse_and_checks", "src.transformation"),
        ("analytics", "src.analytics run"),
        ("quality", "src.analytics test"),
    ]:
        task = BashOperator(
            task_id=name,
            bash_command='set -eu; cd "${OLIST_ROOT:?Set OLIST_ROOT}"; exec .venv/bin/python -m ' + module,
            skip_on_exit_code=None,
            do_xcom_push=False,
        )
        if previous is not None:
            previous >> task
        previous = task
