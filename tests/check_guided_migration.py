"""Compare the linear and DAG databases from equivalent single-threaded guided runs."""
import argparse
import sqlite3
from collections import Counter
from pathlib import Path


def plot_query(filename):
    plot = Path(__file__).resolve().parents[1] / "plots" / filename
    lines = [line[3:] for line in plot.read_text().splitlines() if line.startswith("%% ")]
    lines[0] = lines[0].split(") ", 1)[1]
    return "\n".join(lines)


def compare(old, new):
    assert not list(new.execute("PRAGMA foreign_key_check")), "Dangling stage reference"
    queries = {
        "experiment": "SELECT experiment_id, name FROM experiments",
        "graphs": "SELECT graph_id, node_count, edge_count FROM graphs",
        "filters": """
            SELECT experiment_id, graph_id, dimension_choices, region_filter_options,
                   region_filter_k, region_filter_u, region_filter_commit, total_natural_edges
            FROM region_filter_runs""",
        "partitions": """
            SELECT f.graph_id, f.dimension_choices, p.dimension_choices, p.mt_kahypar_options,
                   p.mt_kahypar_commit, p.cut, p.natural_edges_cut, f.total_natural_edges
            FROM region_filter_partition_runs p JOIN region_filter_runs f USING (filter_run_id)""",
    }
    normalized = {
        "experiment": "SELECT id, name FROM experiments",
        "graphs": "SELECT path, node_count, edge_count FROM graphs",
        "filters": """
            SELECT f.experiment_id, g.path, f.dimension_choices, f.region_filter_options,
                   f.region_filter_k, f.region_filter_u, b.commit_sha, f.total_natural_edges
            FROM region_filter_runs f JOIN graphs g ON g.id = f.graph_id
            JOIN region_filter_builds b ON b.id = f.build_id""",
        "partitions": """
            SELECT g.path, f.dimension_choices, p.dimension_choices, p.mt_kahypar_options,
                   b.commit_sha, p.cut, p.natural_edges_cut, f.total_natural_edges
            FROM mt_kahypar_runs p JOIN region_filter_runs f ON f.id = p.filter_run_id
            JOIN graphs g ON g.id = p.graph_id AND g.id = f.graph_id
            JOIN mt_kahypar_builds b ON b.id = p.build_id""",
        "rating policy plot": plot_query("dag-rating-policy-cut.tex"),
    }
    queries["rating policy plot"] = plot_query("rating-policy-cut.tex")
    for label, sql in queries.items():
        expected = Counter(old.execute(sql))
        actual = Counter(new.execute(normalized[label]))
        assert actual == expected, f"{label}: missing {expected - actual}, extra {actual - expected}"
        assert actual, f"{label}: empty comparison"
        print(f"{label}: matched {sum(actual.values())} rows")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("linear", type=Path)
    parser.add_argument("dag", type=Path)
    args = parser.parse_args()
    with sqlite3.connect(args.linear.resolve().as_uri() + "?mode=ro", uri=True) as old, \
         sqlite3.connect(args.dag.resolve().as_uri() + "?mode=ro", uri=True) as new:
        compare(old, new)
