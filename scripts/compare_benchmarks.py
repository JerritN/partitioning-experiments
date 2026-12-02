"""Combine selected benchmark series into comparison.sqlite (called by Nextflow)."""

import json
from pathlib import Path
import sqlite3
import sys
import tempfile


MATCH_COLUMNS = ["graph_id", "k", "seed", "epsilon", "objective", "num_threads"]
REQUIRED = MATCH_COLUMNS + ["cut", "mt_kahypar_options", "mt_kahypar_commit", "experiment_name"]
RESERVED = {"comparison_run_id", "series", "reference_run_id", "reference_cut", "cut_improvement_pct"}


def identifier(name):
    return '"' + name.replace('"', '""') + '"'


def import_series(db, selection, source, extra):
    name = selection["name"]
    # Reopen each source read-only. Independent outputs can share the same filename.
    db.execute("ATTACH DATABASE ? AS source", (source.resolve().as_uri() + "?mode=ro",))
    with db:
        columns = [row[1] for row in db.execute("PRAGMA source.table_info(runs)")]
        filters = selection["where"]
        missing = set(REQUIRED + extra + list(filters)) - set(columns)
        if missing:
            raise ValueError(f"{name}: missing columns {sorted(missing)}")
        conflicts = RESERVED.intersection(column.lower() for column in columns)
        if conflicts:
            raise ValueError(f"{name}: reserved comparison columns {sorted(conflicts)}")
        existing = {row[1].lower() for row in db.execute("PRAGMA main.table_info(runs)")}
        for column in columns:
            if column.lower() not in existing:
                # No affinity preserves SQLite values across different importer schemas.
                db.execute(f"ALTER TABLE main.runs ADD COLUMN {identifier(column)}")

        fields = ", ".join(map(identifier, columns))
        conditions = " AND ".join(f"{identifier(col)} IS ?" for col in filters)
        query = f"INSERT INTO main.runs (series, {fields}) SELECT ?, {fields} FROM source.runs"
        if conditions:
            query += " WHERE " + conditions
        count = db.execute(query, [name, *filters.values()]).rowcount
        if not count:
            raise ValueError(f"{name}: selection returned no runs")
    db.execute("DETACH DATABASE source")


def match_references(db, reference, extra):
    columns = MATCH_COLUMNS + extra
    fields = ", ".join(map(identifier, columns))
    fields += ", json_extract(mt_kahypar_options, '$.preset_type')"
    query = f"SELECT comparison_run_id, series, {fields} FROM runs"
    references = {}
    updates = []
    for condition in ["=", "<>"]:
        for run_id, series, *values in db.execute(query + f" WHERE series {condition} ?", (reference,)):
            key = tuple(values)
            description = dict(zip(columns + ["preset_type"], key))
            if None in key:
                raise ValueError(f"{series} run {run_id}: missing match value {description}")
            if series == reference:
                if key in references:
                    raise ValueError(f"{series}: duplicate reference for {description}")
                references[key] = run_id
            elif key in references:
                updates.append((references[key], run_id))
            else:
                raise ValueError(f"{series} run {run_id}: missing reference for {description}")
    db.executemany("UPDATE runs SET reference_run_id=? WHERE comparison_run_id=?", updates)


def compare(output, settings, sources):
    extra = settings["match_columns"]
    if not isinstance(extra, list) or not all(isinstance(col, str) for col in extra):
        raise ValueError("match_columns must be a list of shared result columns")
    db = sqlite3.connect(output, uri=True)
    try:
        db.execute("""CREATE TABLE runs (
            comparison_run_id INTEGER PRIMARY KEY, series TEXT NOT NULL,
            reference_run_id INTEGER REFERENCES runs(comparison_run_id))""")
        for selection in settings["series"]:
            import_series(db, selection, sources[selection["database"]], extra)
        with db:
            match_references(db, settings["reference"], extra)
            db.execute("""CREATE VIEW cut_comparisons AS
                SELECT c.*, b.cut AS reference_cut,
                       100.0 * (b.cut - c.cut) / NULLIF(b.cut, 0) AS cut_improvement_pct
                FROM runs AS c JOIN runs AS b ON b.comparison_run_id = c.reference_run_id""")
    finally:
        db.close()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir=".") as temporary:
        output = Path(temporary) / "comparison.sqlite"
        compare(output, json.loads(sys.argv[1]), list(map(Path, sys.argv[2:])))
        output.replace("comparison.sqlite")
