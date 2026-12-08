"""Check the databases produced by the bundled benchmark examples."""
import argparse
import sqlite3
from pathlib import Path


def check(path, guided):
    with sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True) as db:
        assert not db.execute("PRAGMA foreign_key_check").fetchall()
        tables = {name for name, in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
        expected = {"experiments", "graphs", "mt_kahypar_builds", "mt_kahypar_runs"}
        if guided:
            expected.update({"region_filter_runs", "region_filter_builds"})
        assert tables == expected
        rows = db.execute("""
            SELECT g.path, b.commit_sha, p.cut FROM mt_kahypar_runs p
            JOIN graphs g ON p.graph_id = g.id JOIN mt_kahypar_builds b ON p.build_id = b.id
        """).fetchall()
        assert len(rows) == 4 and all(path == "italy.osm.graph" and commit and cut >= 0
                                      for path, commit, cut in rows)
        if guided:
            counts = db.execute("""
                SELECT f.id, count(*), count(DISTINCT p.rating_edge_metadata_policy),
                       min(p.natural_edges_cut >= 0 AND p.natural_edges_cut <= f.total_natural_edges)
                FROM mt_kahypar_runs p JOIN region_filter_runs f ON p.filter_run_id = f.id
                JOIN region_filter_builds b ON f.build_id = b.id
                WHERE p.graph_id = f.graph_id GROUP BY f.id
            """).fetchall()
            assert len(counts) == 2 and all(row[1:] == (2, 2, 1) for row in counts)
        else:
            assert db.execute("SELECT count(DISTINCT k), count(DISTINCT seed) FROM mt_kahypar_runs").fetchone() == (2, 2)


def check_bfs(path):
    with sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True) as db:
        assert not db.execute("PRAGMA foreign_key_check").fetchall()
        seeds = db.execute("""
            SELECT e.seed, count(*), count(DISTINCT e.target_weight), count(DISTINCT e.center),
                   min(e.vertices = e.target_weight AND e.achieved_weight = e.target_weight)
            FROM bfs_extractions e JOIN graphs g ON g.id = e.graph_id
            WHERE g.path = 'italy.osm.graph' GROUP BY e.seed
        """).fetchall()
        assert len(seeds) == 2 and all(row[1:] == (2, 2, 1, 1) for row in seeds)
        filters = db.execute("""
            SELECT extraction_id, count(*), count(DISTINCT region_filter_u)
            FROM region_filter_runs GROUP BY extraction_id
        """).fetchall()
        assert len(filters) == 4 and all(row[1:] == (3, 3) for row in filters)
        pairs = db.execute("""
            SELECT f.id, count(*), count(DISTINCT p.rating_edge_metadata_policy),
                   min(p.extraction_id = f.extraction_id),
                   min(p.natural_edges_cut BETWEEN 0 AND f.total_natural_edges)
            FROM mt_kahypar_runs p JOIN region_filter_runs f ON f.id = p.filter_run_id
            GROUP BY f.id
        """).fetchall()
        assert len(pairs) == 12 and all(row[1:] == (2, 2, 1, 1) for row in pairs)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("plain", type=Path)
    parser.add_argument("guided", type=Path)
    parser.add_argument("--bfs", type=Path, help="database from bfs-region-filter.yaml")
    args = parser.parse_args()
    check(args.plain, False)
    check(args.guided, True)
    if args.bfs:
        check_bfs(args.bfs)
