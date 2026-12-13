"""Build and test the dbt Business Analytics layer (dbt_project/) on top of the warehouse marts.

    python -m src.analytics                          # dbt build: run every model, then every test
    python -m src.analytics test                     # any dbt command and its arguments
    python -m src.analytics build --select marts.sales

The connection comes from environment variables, filled from the local .env for any that are unset. Values are
never printed: dbt's profile (dbt_project/profiles.yml) reads them with env_var(). dbt logs go to logs/dbt/.
"""
import os
import sys
from pathlib import Path

from dotenv import dotenv_values

ROOT = Path(__file__).resolve().parents[2]
PROJECT_DIR = ROOT / "dbt_project"
CONNECTION_KEYS = ("POSTGRES_HOST", "POSTGRES_PORT", "POSTGRES_DB", "POSTGRES_USER", "POSTGRES_PASSWORD")


def dbt_environment(environ: dict[str, str] | None = None, dotenv: dict[str, str | None] | None = None,
                    root: Path = ROOT) -> dict[str, str]:
    """Return the environment for dbt: the process environment wins, .env fills connection keys that are unset."""
    env = dict(os.environ if environ is None else environ)
    values = dotenv_values(root / ".env") if dotenv is None else dotenv
    for key in CONNECTION_KEYS:
        if not env.get(key) and values.get(key):
            env[key] = str(values[key])
    env.setdefault("DBT_LOG_PATH", str(root / "logs" / "dbt"))
    env.setdefault("DBT_SEND_ANONYMOUS_USAGE_STATS", "false")
    env.setdefault("DBT_VERSION_CHECK", "false")
    return env


def dbt_arguments(argv: list[str], project_dir: Path = PROJECT_DIR) -> list[str]:
    """Default to `build` and always point dbt at this repository's project and profile."""
    return [*(argv or ["build"]), "--project-dir", str(project_dir), "--profiles-dir", str(project_dir)]


def main(argv: list[str] | None = None) -> int:
    from dbt.cli.main import dbtRunner  # imported here so --help and unit tests do not need dbt loaded

    os.environ.update(dbt_environment())
    result = dbtRunner().invoke(dbt_arguments(sys.argv[1:] if argv is None else argv))
    if result.exception is not None:
        return 2
    return 0 if result.success else 1


if __name__ == "__main__":
    raise SystemExit(main())
