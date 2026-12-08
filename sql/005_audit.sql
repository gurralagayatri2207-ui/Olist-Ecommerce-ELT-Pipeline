-- Run history and data quality results of the transformation pipeline (src/transformation).
CREATE SCHEMA IF NOT EXISTS audit;

CREATE TABLE IF NOT EXISTS audit.pipeline_runs (
    run_id             text        PRIMARY KEY,
    started_at         timestamptz NOT NULL,
    finished_at        timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status             text        NOT NULL CHECK (status IN ('succeeded', 'failed')),
    full_refresh       boolean     NOT NULL,
    source_fingerprint text,
    models             jsonb       NOT NULL DEFAULT '[]'::jsonb,
    error              text
);

CREATE TABLE IF NOT EXISTS audit.dq_results (
    run_id        text        NOT NULL REFERENCES audit.pipeline_runs (run_id),
    check_name    text        NOT NULL,
    severity      text        NOT NULL CHECK (severity IN ('error', 'warn')),
    failing_rows  bigint      NOT NULL CHECK (failing_rows >= 0),
    passed        boolean     NOT NULL,
    description   text        NOT NULL,
    checked_at    timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (run_id, check_name)
);
