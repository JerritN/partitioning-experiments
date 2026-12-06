"""Compare the linear and DAG databases from equivalent single-threaded guided runs."""
import argparse
import sqlite3
from collections import Counter
from pathlib import Path


def schema(db):
    tables = db.execute("SELECT name FROM sqlite_master WHERE type = 'table'")
    return {
        name: dict(db.execute("SELECT name, type FROM pragma_table_info(?)", (name,)))
        for (name,) in tables
    }


def compare(old, new):
    assert schema(old) == schema(new), "Different sets of tables, columns or column types"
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
    plot = Path(__file__).resolve().parents[1] / "plots/rating-policy-cut.tex"
    lines = [line[3:] for line in plot.read_text().splitlines() if line.startswith("%% ")]
    lines[0] = lines[0].split(") ", 1)[1]
    queries["rating policy plot"] = "\n".join(lines)
    for label, sql in queries.items():
        expected = Counter(old.execute(sql))
        actual = Counter(new.execute(sql))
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
