"""Read Olist files without modifying or coercing source values."""
import csv
from collections.abc import Iterator, Mapping
from pathlib import Path
from typing import TextIO


def discover(directory: Path, filenames: list[str]) -> dict[str, Path]:
    """Return paths of expected regular files, in manifest order."""
    return {name: directory / name for name in filenames if (directory / name).is_file()}


def read_csv(stream: TextIO) -> tuple[list[str], Iterator[tuple[int, dict[str, str]]]]:
    reader = csv.reader(stream, strict=True)
    header = next(reader, [])
    if not header or any(not name.strip() for name in header) or len(header) != len(set(header)):
        raise ValueError("CSV header is empty or has blank or repeated column names")

    def records() -> Iterator[tuple[int, dict[str, str]]]:
        for values in reader:
            if len(values) != len(header):
                raise ValueError(f"CSV record ending on line {reader.line_num} has the wrong number of fields")
            yield reader.line_num, dict(zip(header, values, strict=True))

    return header, records()


def missing_columns(header: list[str], required: Mapping[str, object]) -> list[str]:
    return sorted(required.keys() - set(header))
