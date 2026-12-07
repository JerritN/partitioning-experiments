# Workflow-defined experiment DAG

The opt-in prototype takes a map of stage IDs to input maps. The workflow registers those IDs, adds its own stages or dimensions, and binds consumer input roles to producer stage IDs. The YAML may supply named dimension choices and whole-value references including record fields. Stage declaration order is irrelevant. To repeat identical tool arguments, reference a repetition dimension alongside the options map.

Run the guided example with an accessible Mt-KaHyPar checkout and METIS graph directory:

```bash
nextflow run workflows/prototype_dag.nf \
    --experiment dag-revision-comparison.yaml \
    --repository /path/to/mt-kahypar --graph_dir /path/to/graphs
```

The guided workflow publishes `runs_<experiment name>.sqlite` with an `experiments` table and one table per stage. The workflow supplies the experiment row and registers each stage's metadata as a table.

`database.TableBuilder.build(name, rows, foreignTables)` accepts a channel of `(key, fields)` and an optional map from column name to target table name. A reference field contains the target row's original key, which can be a structured run key. When the input closes, the builder emits one prepared `Table` containing the collected rows, local key-to-ID index, and inferred schema. IDs follow arrival order. IDs are local to the database. Compare runs across files using dimension choices, graph paths and revisions.

`DatabaseBuilder.build([graphs, builds, runs])` takes the channels of prepared tables. It connects the indexes, calls each table’s `writeRows(indexes)` method, and returns the schema and JSONL files for the SQLite loader. The table infers data columns from observed fields. An empty table retains its ID and reference columns. Absent fields read as NULL. Literal booleans and numeric RESULT values are parsed before table assembly, and numeric 0 and 1 retain their integer type.

| Table | Contents and links |
|---|---|
| graphs | One row per graph run with its input path and node and edge counts |
| region_filter_builds, mt_kahypar_builds | Requested revision and resolved commit per build run |
| region_filter_runs | Filter options and natural edge count, linked to graph and filter build |
| mt_kahypar_runs | Parsed RESULT fields, effective options and natural edges cut, linked to graph, filter run and partitioner build |

For example, join `mt_kahypar_runs.build_id = mt_kahypar_builds.id` to retrieve `commit_sha`. The prototype plot template is `plots/dag-rating-policy-cut.tex`. Both revisions in the example must support the guided command line and RESULT output.

For a comparison against the linear benchmark, use `two-hop-guidance-road.yaml` with `bench_region_filter_integration.nf` and its converted counterpart `dag-two-hop-guidance-road.yaml` with `prototype_dag.nf`. Use the same graph files and tool revisions, and give the workflows separate Nextflow output directories. Both databases are named `runs_two-hop-guidance-road.sqlite`. Compare them from the repository root:

```bash
python3 tests/check_guided_migration.py linear/runs_two-hop-guidance-road.sqlite dag/runs_two-hop-guidance-road.sqlite
```

The comparison checks foreign keys and compares graph counts, filter and partition measurements by dimension choice, and the query from the rating-policy plot. It expects single-threaded runs and data for that plot (Italy, two-hop enabled, filter k=8 and a positive baseline cut). Execution IDs, source YAML and elapsed times vary between runs.

## Planning and execution

A stage varies over the union of its input dimensions and its producers' dimensions. Its key identifies its stage and choice labels. To find the run required for a role, the compiler projects the consumer's choices onto the producer's dimensions. Two paths to the same graph therefore select the same graph run. An independent revision dimension multiplies builds and downstream partitions while filter runs remain reusable.

`ExperimentInputs` reads YAML; `ExperimentBuilder(name)` also supports fully programmatic construction with `dimension`, `ref`, `stage`, and `bind`. `compile()` returns plans indexed by stage ID. Each run exposes its key, resolved inputs, choices and direct dependency keys by role.

The example registers one primary output channel per producer and uses `requestsFrom(outputs)` to materialize the bindings. For explicit channel selection, `requestsWith(channelsByRole)` uses the same keys. Both emit tuples of the planned run and a role-to-payload map; each payload contains the fields following its producer key. Producers can serve many consumer runs. Each required key must resolve to one value.

For one consumer, `requestsFrom(outputs) { run, inputs -> ... }` projects directly into its input tuple. Keep the resolved channel when both execution and database collection need it.
