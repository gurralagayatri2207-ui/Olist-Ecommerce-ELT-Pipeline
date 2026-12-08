"""Run the complete Olist ELT pipeline: validate -> load -> transform.

Each step is the existing module CLI run in its own process (same logs and reports as running it by hand).
The pipeline stops at the first failing step and returns its exit code.

    python -m src.pipeline                     # all steps
    python -m src.pipeline --full-refresh      # rebuild marts even if RAW is unchanged
    python -m src.pipeline --from-step transform
"""
import argparse
import logging
import subprocess
import sys
import time

STEPS = {
    "validate": ["-m", "src.validation"],
    "load": ["-m", "src.loading"],
    "transform": ["-m", "src.transformation"],
}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Run the Olist E-Commerce ELT pipeline end to end.")
    parser.add_argument("--from-step", choices=STEPS, default="validate", help="Start at this step.")
    parser.add_argument("--skip-validate", action="store_true", help="Skip the CSV profiling/validation step.")
    parser.add_argument("--full-refresh", action="store_true", help="Pass --full-refresh to the transform step.")
    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    log = logging.getLogger("olist.pipeline")

    names = list(STEPS)[list(STEPS).index(args.from_step):]
    if args.skip_validate and "validate" in names:
        names.remove("validate")
    started = time.perf_counter()
    for name in names:
        command = [sys.executable, *STEPS[name]]
        if name == "transform" and args.full_refresh:
            command.append("--full-refresh")
        log.info("=== step %s: %s", name, " ".join(command[1:]))
        step_started = time.perf_counter()
        code = subprocess.call(command)
        seconds = time.perf_counter() - step_started
        if code != 0:
            log.error("=== step %s FAILED (exit %d) after %.1fs; later steps were not run", name, code, seconds)
            return code
        log.info("=== step %s ok (%.1fs)", name, seconds)
    log.info("=== pipeline succeeded: %s in %.1fs", " -> ".join(names), time.perf_counter() - started)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
