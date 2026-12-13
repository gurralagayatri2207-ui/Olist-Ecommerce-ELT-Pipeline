-- Run history and data quality results of the transformation pipeline (src/transformation).
CREATE SCHEMA IF NOT EXISTS audit;

CREATE TABLE IF NOT EXISTS audit.pipeline_runs (
    run_id             text        PRIMARY KEY,
    started_at         timestamptz NOT NULL,
    finished_at        timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status             text        NOT NULL CHECK (status IN ('succeeded', 'verified', 'failed')),
    full_refresh       boolean     NOT NULL,
    source_fingerprint text,
    models             jsonb       NOT NULL DEFAULT '[]'::jsonb,
    error              text
);

-- Upgrade the original two-state constraint once.
DO $$
BEGIN
    IF EXISTS (SELECT FROM pg_constraint WHERE conrelid = 'audit.pipeline_runs'::regclass
               AND conname = 'pipeline_runs_status_check' AND pg_get_constraintdef(oid) NOT LIKE '%verified%') THEN
        ALTER TABLE audit.pipeline_runs DROP CONSTRAINT pipeline_runs_status_check;
        ALTER TABLE audit.pipeline_runs ADD CONSTRAINT pipeline_runs_status_check
            CHECK (status IN ('succeeded', 'verified', 'failed'));
    END IF;
END $$;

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
