"""Check the databases produced by the bundled benchmark examples."""
import argparse
import json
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


def check_natural_cuts_builds(db):
    builds = db.execute("SELECT id, commit_sha, tools, build_options FROM builds").fetchall()
    assert builds
    for build, commit, names, options in builds:
        assert commit and set(json.loads(names)) == {"mt_kahypar", "natural_cuts"}
        assert set(json.loads(options)["target"]) == {"MtKaHyPar", "NaturalCuts"}
        regions = db.execute("SELECT method, regions, options FROM voronoi_runs WHERE build_id = ?", (build,)).fetchall()
        assert regions and all(method == "voronoi-regions" and count == json.loads(opts)["num_regions"] == 16
                               for method, count, opts in regions)
        methods = db.execute("SELECT DISTINCT method FROM natural_edge_runs WHERE build_id = ?", (build,)).fetchall()
        assert methods == [("region-cuts",)]
    return [row[0] for row in builds]


def check_coarsening(path):
    """Check the example for each requested revision, including build reuse across stages."""
    with sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True) as db:
        assert not db.execute("PRAGMA foreign_key_check").fetchall()
        for build in check_natural_cuts_builds(db):
            pairs = db.execute("""
                SELECT r.seed, e.margin, count(*), count(DISTINCT p.rating_edge_metadata_policy),
                       min(p.natural_edges_cut BETWEEN 0 AND e.total_natural_edges)
                FROM mt_kahypar_runs p JOIN natural_edge_runs e ON p.edge_run_id = e.id
                JOIN voronoi_runs r ON r.id = e.region_run_id
                WHERE p.build_id = ? AND p.build_id = e.build_id AND e.build_id = r.build_id
                  AND p.graph_id = e.graph_id AND e.graph_id = r.graph_id
                GROUP BY r.seed, e.margin ORDER BY r.seed, e.margin
            """, (build,)).fetchall()
            assert pairs == [(seed, margin, 2, 2, 1) for seed in (1, 2) for margin in (0, 1)]
            for table, count in (("voronoi_runs", 2), ("natural_edge_runs", 4), ("mt_kahypar_runs", 8)):
                assert db.execute(f"SELECT count(*) FROM {table} WHERE build_id = ?", (build,)).fetchone() == (count,)


def check_consensus(path):
    """Check nested membership, threshold deduplication and paired policies."""
    with sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True) as db:
        assert not db.execute("PRAGMA foreign_key_check").fetchall()
        for table, count in (("graphs", 1), ("builds", 1), ("voronoi_runs", 8),
                             ("natural_edge_runs", 8), ("edge_ensembles", 6),
                             ("ensemble_members", 14), ("edge_selections", 14), ("mt_kahypar_runs", 28)):
            assert db.execute(f"SELECT count(*) FROM {table}").fetchone() == (count,)

        check_natural_cuts_builds(db)
        groups = db.execute("SELECT id, dimension_choices, size, distinct_edges FROM edge_ensembles").fetchall()
        seen = set()
        for ensemble, choices, size, distinct in groups:
            key = json.loads(choices)
            repetition = key["repetition"]
            assert key == {"repetition": repetition, "size": size}
            seen.add((repetition, size))
            members = db.execute("""
                SELECT r.seed, e.total_natural_edges FROM ensemble_members m
                JOIN natural_edge_runs e ON m.edge_run_id = e.id
                JOIN voronoi_runs r ON e.region_run_id = r.id
                WHERE m.ensemble_id = ? ORDER BY r.seed
            """, (ensemble,)).fetchall()
            assert [seed for seed, _ in members] == [(repetition - 1) * 4 + i for i in range(1, size + 1)]
            selections = db.execute("""
                SELECT s.minimum_occurrences, s.total_natural_edges, count(p.id),
                       count(DISTINCT p.rating_edge_metadata_policy),
                       min(p.natural_edges_cut BETWEEN 0 AND s.total_natural_edges)
                FROM edge_selections s JOIN mt_kahypar_runs p ON p.selection_id = s.id
                WHERE s.ensemble_id = ? GROUP BY s.id ORDER BY s.minimum_occurrences
            """, (ensemble,)).fetchall()
            assert [row[0] for row in selections] == list(range(1, size + 1))
            assert all(row[2:] == (2, 2, 1) for row in selections)
            totals = [row[1] for row in selections]
            assert totals[0] == distinct and totals == sorted(totals, reverse=True)
            # An edge appearing k times passes exactly k of the example's thresholds.
            assert sum(totals) == sum(count for _, count in members)
        assert seen == {(rep, size) for rep in (1, 2) for size in (1, 2, 4)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("plain", type=Path)
    parser.add_argument("guided", type=Path)
    parser.add_argument("--bfs", type=Path, help="database from bfs-region-filter.yaml")
    parser.add_argument("--coarsening", type=Path, help="database from guided-coarsening.yaml")
    parser.add_argument("--consensus", type=Path, help="database from edge-consensus.yaml")
    args = parser.parse_args()
    check(args.plain, False)
    check(args.guided, True)
    if args.bfs:
        check_bfs(args.bfs)
    if args.coarsening:
        check_coarsening(args.coarsening)
    if args.consensus:
        check_consensus(args.consensus)
