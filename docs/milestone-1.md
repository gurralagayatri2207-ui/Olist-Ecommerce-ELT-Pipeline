# Milestone 1 verification

The project folder is `Olist-Ecommerce-ELT-Pipeline` on Windows (build 26300). During M1 the folder also held an unrelated Java project, which has since been moved out. The Olist E-Commerce ELT Data Pipeline uses the folder root as its project directory. No existing Olist data or virtual environment was found in the workspace scan.

## Environment and commands

| Command or operation | Result |
|---|---|
| `python --version`, `python -m pip --version`, `py -0p` | Failed because Windows application aliases could not launch. |
| `pip --version` and `git --version` | Passed. System pip 26.2.1, Git 2.56.1.windows.1. |
| `git status --short` | Workspace root has no Git repository. |
| `& "$env:LOCALAPPDATA/Python/pythoncore-3.14-64/python.exe" -m venv .venv` | Passed. The underlying executable bypassed the alias. |
| `./.venv/Scripts/python -m pip install pandas numpy SQLAlchemy psycopg2-binary python-dotenv pytest requests PyYAML` | Passed. |
| `./.venv/Scripts/python --version` and `./.venv/Scripts/python -m pip check` | Python 3.14.7, no broken requirements. |
| `curl.exe --fail --location --silent --show-error --max-time 120 https://www.kaggle.com/api/v1/datasets/download/olistbr/brazilian-ecommerce --output olist-download.zip` | Failed with a Windows Schannel error. |
| `urllib.request.urlretrieve` against the same official endpoint | Passed without authentication. Received a 44,717,580-byte ZIP. |
| Python `ZipFile.testzip()`, expected member check, and byte-for-byte extraction | Passed. Verified and extracted all nine expected members. |
| `./.venv/Scripts/python -m src.validation` | Passed. Wrote both quality reports and exited 0. |
| `./.venv/Scripts/python -m pytest -q` before adding `pytest.ini` | Failed during collection because it discovered the unrelated Java project's tests (since moved out) and their packages were absent from the Olist environment. |
| `./.venv/Scripts/python -m pytest -q` with `testpaths = tests` | Passed. 25 Olist tests. |
| `docker version` | Docker CLI 29.9.3 responded. The engine connection failed. |
| `docker compose -f docker/compose.yml config --quiet` with a temporary placeholder password in the command environment | Passed with a Docker user-config access warning. |
| `./.venv/Scripts/python -m src.loading.postgres` | Failed with `OperationalError`. No local PostgreSQL service or `psql` was detected, and the DDL was not run. |

## Dataset results

| Dataset | Parsed records |
|---|---:|
| Customers | 99,441 |
| Orders | 99,441 |
| Order items | 112,650 |
| Order payments | 103,886 |
| Order reviews | 99,224 |
| Products | 32,951 |
| Sellers | 3,095 |
| Geolocation | 1,000,163 |
| Category translations | 71 |
| **Total** | **1,550,922** |

The configured checks found zero critical nulls, invalid values, duplicate declared keys, and orphan rows across six relationships. Geolocation contained 261,831 exact repeats beyond the first occurrence of each record. It has no declared natural key, so exact repeats are recorded as informational. The local [Markdown report](../data/processed/olist_quality.md) and [JSON report](../data/processed/olist_quality.json) contain the full results. Regenerate them with the validation command after downloading the data.

M2 can begin once PostgreSQL is reachable. Stage the original exports, reconcile the staged row counts with this baseline, and define how to preserve source geolocation rows while deriving ZIP-level lookup data.
