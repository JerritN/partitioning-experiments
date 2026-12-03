#!/usr/bin/env python3
"""Read the staged JSONL tables; publish the database after all inserts succeed."""
import json
import sqlite3
from pathlib import Path
from tempfile import TemporaryDirectory


def identifier(name):
    if not name or chr(0) in name:
        raise ValueError(f"Invalid SQLite identifier: {name!r}")
    return '"' + name.replace('"', '""') + '"'


def unique_fields(pairs):
    result = {}
    seen = set()
    for name, value in pairs:
        if name.lower() in seen:
            raise ValueError(f"Duplicate column: {name}")
        seen.add(name.lower())
        result[name] = value
    return result


def records(path):
    with path.open(encoding="utf-8") as lines:
        for index, line in enumerate(lines, 1):
            try:
                row = json.loads(line, object_pairs_hook=unique_fields)
                if not isinstance(row, dict) or not row:
                    raise ValueError("Expected a nonempty object")
                yield row
            except ValueError as error:
                raise ValueError(f"{path}:{index}: {error}") from error


def column_type(value):
    if value is None:
        return ""
    if isinstance(value, int):
        return "INTEGER"
    if isinstance(value, float):
        return "REAL"
    if isinstance(value, str):
        return "TEXT"
    raise ValueError("Expected a scalar column value")


def write_table(db, path):
    columns = {}
    for row in records(path):
        for name, value in row.items():
            types = columns.setdefault(name, set())
            if value is not None:
                types.add(column_type(value))
    if not columns:
        raise ValueError(f"Cannot infer columns from empty input: {path}")
    definitions = []
    for name, types in columns.items():
        affinity = next((t for t in ("TEXT", "REAL", "INTEGER") if t in types), "")
        definitions.append(f"{identifier(name)} {affinity}")
    table = identifier(path.stem)
    db.execute(f"CREATE TABLE {table} ({', '.join(definitions)})")
    placeholders = ", ".join("?" for _ in columns)
    values = (tuple(row.get(col) for col in columns) for row in records(path))
    db.executemany(f"INSERT INTO {table} VALUES ({placeholders})", values)


if __name__ == "__main__":
    with TemporaryDirectory(dir=".") as temporary:
        output = Path(temporary) / "database.sqlite"
        db = sqlite3.connect(output)
        try:
            with db:
                for source in sorted(Path("tables").iterdir()):
                    if source.suffix != ".jsonl":
                        raise ValueError(f"Expected a .jsonl table: {source}")
                    write_table(db, source)
        finally:
            db.close()
        output.replace("database.sqlite")
