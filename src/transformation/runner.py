"""Build STAGING, INTERMEDIATE and MART in PostgreSQL from the committed RAW versions, then run quality checks.

The SQL lives in sql/0x0_*.sql. Each file is split on "-- model: schema.table" and "-- check: name | severity |
description" markers; text before the first marker is setup (schemas, functions). Everything runs in ONE database
transaction: if a model fails or an error-severity check fails, the transaction rolls back and the previously
published marts stay untouched (no partial or lost data).
"""
import json
import logging
import re
import time
from dataclasses import dataclass, field
from hashlib import sha256
from pathlib import Path
from typing import Any

SQL_DIR = Path(__file__).resolve().parents[2] / "sql"
AUDIT_DDL = "005_audit.sql"
RECONCILE_SQL = "003_validate_raw_olist.sql"
MODEL_FILES = ("010_staging.sql", "020_intermediate.sql", "030_marts.sql")
CHECK_FILE = "040_data_quality.sql"
SEVERITIES = ("error", "warn")
# Share the loader lock so verification and staging see the same batch.
ADVISORY_LOCK = (1794468187, 1750492461)

_MARKER = re.compile(r"^--\s*(model|check):\s*(.*?)\s*$")
_MODEL_NAME = re.compile(r"^[a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*$")
_CHECK_NAME = re.compile(r"^[a-z_][a-z0-9_]*$")

LOGGER = logging.getLogger("olist.transformation")


class TransformationError(RuntimeError):
    """A failure with a message that is safe to put in reports."""


@dataclass(frozen=True)
class Block:
    kind: str                 # "setup", "model" or "check"
    name: str
    sql: str
    severity: str | None = None
    description: str = ""


@dataclass
class CheckResult:
    name: str
    severity: str
    failing_rows: int
    description: str

    @property
    def passed(self) -> bool:
        return self.failing_rows == 0

    def to_dict(self) -> dict[str, Any]:
        return {"name": self.name, "severity": self.severity, "failing_rows": self.failing_rows,
                "passed": self.passed, "description": self.description}


@dataclass
class RunSummary:
    run_id: str
    status: str = "running"
    full_refresh: bool = False
    source_fingerprint: str | None = None
    models: list[dict[str, Any]] = field(default_factory=list)
    checks: list[CheckResult] = field(default_factory=list)
    reason: str | None = None

    @property
    def failed_errors(self) -> list[CheckResult]:
        return [c for c in self.checks if c.severity == "error" and not c.passed]

    @property
    def warnings(self) -> list[CheckResult]:
        return [c for c in self.checks if c.severity == "warn" and not c.passed]

    def to_dict(self) -> dict[str, Any]:
        return {"run_id": self.run_id, "status": self.status, "full_refresh": self.full_refresh,
                "source_fingerprint": self.source_fingerprint, "reason": self.reason, "models": self.models,
                "checks": [c.to_dict() for c in self.checks]}


def parse_blocks(text: str, source: str = "<sql>") -> list[Block]:
    """Split a SQL file into setup/model/check blocks. Raises ValueError on malformed or duplicate markers."""
    blocks: list[Block] = []
    kind, name, severity, description = "setup", f"{source}:setup", None, ""
    lines: list[str] = []

    def flush() -> None:
        body = "\n".join(lines).strip()
        meaningful = [ln for ln in body.splitlines() if ln.strip() and not ln.strip().startswith("--")]
        if meaningful:
            blocks.append(Block(kind, name, body, severity, description))
        elif kind != "setup":
            raise ValueError(f"{source}: {kind} '{name}' has no SQL")

    for line in text.splitlines():
        match = _MARKER.match(line)
        if not match:
            lines.append(line)
            continue
        flush()
        lines = []
        kind, header = match.group(1), match.group(2)
        if kind == "model":
            if not _MODEL_NAME.match(header):
                raise ValueError(f"{source}: model name must be schema.table, got '{header}'")
            name, severity, description = header, None, ""
        else:
            parts = [part.strip() for part in header.split("|")]
            if len(parts) != 3 or not _CHECK_NAME.match(parts[0]) or parts[1] not in SEVERITIES or not parts[2]:
                raise ValueError(f"{source}: check header must be 'name | error|warn | description', got '{header}'")
            name, severity, description = parts
    flush()

    seen: set[str] = set()
    for block in blocks:
        if block.kind != "setup" and block.name in seen:
            raise ValueError(f"{source}: duplicate {block.kind} '{block.name}'")
        seen.add(block.name)
    return blocks


def load_blocks(filename: str, sql_dir: Path = SQL_DIR) -> list[Block]:
    return parse_blocks((sql_dir / filename).read_text(encoding="utf-8"), filename)


def verify_raw(cursor: Any, sql_dir: Path = SQL_DIR) -> str:
    """Require every expected file to have a reconciled committed version; return a fingerprint of the newest ones."""
    cursor.execute("SELECT to_regclass('raw.olist_ingested_files') IS NOT NULL")
    if not cursor.fetchone()[0]:
        raise TransformationError("RAW is empty. Run 'python -m src.loading' first.")
    cursor.execute((sql_dir / RECONCILE_SQL).read_text(encoding="utf-8"))
    newest: dict[str, tuple[str, Any]] = {}
    problems = []
    for source_file, digest, _source_rows, _loaded_rows, matches, loaded_at in cursor.fetchall():
        if digest is None:
            problems.append(f"{source_file} is not loaded")
            continue
        if not matches:
            problems.append(f"{source_file} ({digest[:12]}) does not reconcile")
        if source_file not in newest or (loaded_at, digest) > newest[source_file][::-1]:
            newest[source_file] = (digest, loaded_at)
    if problems:
        raise TransformationError("RAW is not ready: " + "; ".join(sorted(problems)))
    canonical = ";".join(f"{name}={digest}" for name, (digest, _) in sorted(newest.items()))
    return sha256(canonical.encode()).hexdigest()


def _already_built(cursor: Any, fingerprint: str, models: list[str]) -> bool:
    cursor.execute("""
        SELECT source_fingerprint FROM audit.pipeline_runs
        WHERE status = 'succeeded' ORDER BY finished_at DESC LIMIT 1
    """)
    row = cursor.fetchone()
    cursor.execute("SELECT bool_and(to_regclass(name) IS NOT NULL) FROM unnest(%s::text[]) t(name)", (models,))
    return row is not None and row[0] == fingerprint and cursor.fetchone()[0]


def run(cursor: Any, run_id: str, *, full_refresh: bool = False, sql_dir: Path = SQL_DIR,
        summary: RunSummary | None = None) -> RunSummary:
    """Run inside an open transaction. Raises TransformationError (caller must roll back) on any failure.

    Pass ``summary`` to keep the partial results (fingerprint, models, checks) when an exception is raised.
    """
    summary = summary if summary is not None else RunSummary(run_id, full_refresh=full_refresh)
    cursor.execute("SELECT pg_advisory_xact_lock(%s, %s)", ADVISORY_LOCK)
    cursor.execute((sql_dir / AUDIT_DDL).read_text(encoding="utf-8"))
    digest = sha256(verify_raw(cursor, sql_dir).encode())
    for filename in (*MODEL_FILES, CHECK_FILE, RECONCILE_SQL):
        digest.update(sha256((sql_dir / filename).read_bytes()).digest())
    summary.source_fingerprint = digest.hexdigest()
    models = [b.name for file in MODEL_FILES for b in load_blocks(file, sql_dir) if b.kind == "model"]
    skip = not full_refresh and _already_built(cursor, summary.source_fingerprint, models)
    if skip:
        summary.status, summary.reason = "skipped", "RAW and SQL unchanged since the last successful build"
        LOGGER.info("Skipped: %s (use --full-refresh to rebuild)", summary.reason)

    for filename in (() if skip else MODEL_FILES):
        for block in load_blocks(filename, sql_dir):
            started = time.perf_counter()
            cursor.execute(block.sql)
            if block.kind != "model":
                continue
            cursor.execute(f"ANALYZE {block.name}")  # name validated by _MODEL_NAME
            cursor.execute(f"SELECT count(*) FROM {block.name}")
            rows = cursor.fetchone()[0]
            seconds = round(time.perf_counter() - started, 2)
            summary.models.append({"model": block.name, "rows": rows, "seconds": seconds})
            LOGGER.info("built %-38s %10d rows  %6.2fs", block.name, rows, seconds)

    for block in load_blocks(CHECK_FILE, sql_dir):
        cursor.execute(block.sql)
        if block.kind != "check":
            continue
        failing = cursor.fetchone()[0]
        if failing is None or failing < 0:
            raise TransformationError(f"Invalid failure count for {block.name}")
        failing = int(failing)
        result = CheckResult(block.name, block.severity, failing, block.description)
        summary.checks.append(result)
        level = logging.INFO if result.passed else (logging.ERROR if result.severity == "error" else logging.WARNING)
        LOGGER.log(level, "check %-40s %-5s failing=%d", result.name, result.severity, failing)

    if summary.failed_errors:
        names = ", ".join(c.name for c in summary.failed_errors)
        raise TransformationError(f"{len(summary.failed_errors)} error check(s) failed: {names}")

    if skip:
        _record(cursor, summary, "verified", None, started_at=None)
        return summary
    _record(cursor, summary, "succeeded", None, started_at=None)
    summary.status = "succeeded"
    return summary


def _record(cursor: Any, summary: RunSummary, status: str, error: str | None, started_at: Any) -> None:
    cursor.execute("""
        INSERT INTO audit.pipeline_runs (run_id, started_at, finished_at, status, full_refresh, source_fingerprint, models, error)
        VALUES (%s, coalesce(%s, transaction_timestamp()), clock_timestamp(), %s, %s, %s, %s::jsonb, %s)
    """, (summary.run_id, started_at, status, summary.full_refresh, summary.source_fingerprint,
          json.dumps(summary.models), error))
    for check in summary.checks:
        cursor.execute("""
            INSERT INTO audit.dq_results (run_id, check_name, severity, failing_rows, passed, description)
            VALUES (%s, %s, %s, %s, %s, %s)
        """, (summary.run_id, check.name, check.severity, check.failing_rows, check.passed, check.description))


def record_failure(cursor: Any, summary: RunSummary, error: str, started_at: Any, sql_dir: Path = SQL_DIR) -> None:
    """Called in a NEW transaction after the build rolled back, so failed runs and their checks stay visible."""
    cursor.execute((sql_dir / AUDIT_DDL).read_text(encoding="utf-8"))
    _record(cursor, summary, "failed", error, started_at)
