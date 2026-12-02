import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from compare_benchmarks import compare


class BenchmarkComparisonTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        self.sources = []
        self.output = root / "comparison.sqlite"
        self.settings = {"reference": "plain", "match_columns": [], "series": []}
        for index, name in enumerate(["plain", "guided"]):
            folder = root / name
            folder.mkdir()
            source = folder / "runs.sqlite"
            self.sources.append(source)
            self.settings["series"].append({"name": name, "database": index, "where": {}})
            with sqlite3.connect(source) as db:
                db.execute("""CREATE TABLE runs AS SELECT 'Italy' AS graph_id, 8 AS k,
                    2 AS seed, 0.03 AS epsilon, 'cut' AS objective, 1 AS num_threads,
                    '{"preset_type":"default"}' AS mt_kahypar_options,
                    ? AS experiment_name, ? AS mt_kahypar_commit, ? AS cut""",
                           (name, name, 100 - 10 * index))
                if name == "guided":
                    db.execute("ALTER TABLE runs ADD COLUMN region_filter_k INTEGER DEFAULT 8")
                    db.execute("INSERT INTO runs SELECT * FROM runs")
                    db.execute("UPDATE runs SET region_filter_k=16, cut=105 WHERE rowid=2")

    def test_shared_reference_and_union_of_columns(self):
        compare(self.output, self.settings, self.sources)
        with sqlite3.connect(self.output) as db:
            rows = db.execute("""SELECT region_filter_k, cut_improvement_pct FROM cut_comparisons
                                 ORDER BY region_filter_k""").fetchall()
            self.assertEqual(rows, [(8, 10.0), (16, -5.0)])
            self.assertIsNone(db.execute("SELECT region_filter_k FROM runs WHERE series='plain'").fetchone()[0])

    def test_ambiguous_and_missing_reference(self):
        with sqlite3.connect(self.sources[0]) as db:
            db.execute("INSERT INTO runs SELECT * FROM runs")
        with self.assertRaisesRegex(ValueError, "duplicate reference"):
            compare(self.output, self.settings, self.sources)
        self.output.unlink()
        with sqlite3.connect(self.sources[0]) as db:
            db.execute("DELETE FROM runs WHERE rowid=2")
            db.execute("UPDATE runs SET seed=3")
        with self.assertRaisesRegex(ValueError, "missing reference"):
            compare(self.output, self.settings, self.sources)


if __name__ == "__main__":
    unittest.main()
