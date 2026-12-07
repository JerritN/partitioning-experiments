#!/usr/bin/env python3
"""Load builder-generated DDL and JSONL rows in a single transaction."""
import json
import sqlite3
from pathlib import Path
from tempfile import TemporaryDirectory


def quote(name):
    return '"' + name.replace('"', '""') + '"'


def load(schema, tables, destination):
    with TemporaryDirectory(dir=destination.parent) as tmp:
        pending = Path(tmp) / "database.sqlite"
        db = sqlite3.connect(pending)
        try:
            db.execute("PRAGMA foreign_keys = ON")
            db.executescript("BEGIN; " + schema.read_text(encoding="utf-8"))
            db.execute("PRAGMA defer_foreign_keys = ON")
            names = {name for name, in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
            if {path.name for path in tables.iterdir()} != {name + ".jsonl" for name in names}:
                raise ValueError("Staged table files differ from schema")
            for name in sorted(names):
                with (tables / (name + ".jsonl")).open(encoding="utf-8") as rows:
                    for number, line in enumerate(rows, 1):
                        try:
                            row = json.loads(line)
                            columns = ", ".join(map(quote, row))
                            placeholders = ", ".join("?" for _ in row)
                            db.execute(f"INSERT INTO {quote(name)} ({columns}) VALUES ({placeholders})",
                                       tuple(row.values()))
                        except (ValueError, sqlite3.Error) as error:
                            raise ValueError(f"{name}, row {number}: {error}") from error
            db.commit()
        finally:
            db.close()
        pending.replace(destination)


if __name__ == "__main__":
    load(Path("schema.sql"), Path("tables"), Path("database.sqlite"))
