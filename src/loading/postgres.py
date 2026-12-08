"""Create a PostgreSQL engine and verify connectivity with SELECT 1."""
import argparse
import logging
import os

from dotenv import dotenv_values
from sqlalchemy import create_engine, text
from sqlalchemy.engine import Engine, URL
from sqlalchemy.exc import SQLAlchemyError


def create_postgres_engine(*, database: str | None = None) -> Engine:
    settings = {**dotenv_values(".env"), **os.environ}
    url = URL.create(
        "postgresql+psycopg2",
        username=settings.get("POSTGRES_USER", "olist"),
        password=settings.get("POSTGRES_PASSWORD") or None,
        host=settings.get("POSTGRES_HOST", "localhost"),
        port=int(settings.get("POSTGRES_PORT", "5433")),
        database=database or settings.get("POSTGRES_DB", "ecommerce_dw"),
    )
    return create_engine(url, connect_args={"connect_timeout": 5}, pool_pre_ping=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database", help="Override the database for this read-only check.")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    try:
        engine = create_postgres_engine(database=args.database)
        try:
            with engine.connect() as connection:
                if connection.execute(text("SELECT 1")).scalar_one() != 1:
                    raise RuntimeError("Unexpected connectivity response")
        finally:
            engine.dispose()
    except (SQLAlchemyError, ValueError, RuntimeError) as exc:
        logging.error("PostgreSQL connectivity check failed (%s). Check local connection settings and server availability.",
                      type(exc).__name__)
        return 1
    logging.info("PostgreSQL responded to SELECT 1")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
