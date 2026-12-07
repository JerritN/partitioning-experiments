# Workflow-defined experiment DAG

The opt-in prototype takes a map of stage IDs to input maps. The workflow registers those IDs, adds its own stages or dimensions, and binds consumer input roles to producer stage IDs. The YAML may supply named dimension choices and whole-value references including record fields. Stage declaration order is irrelevant. To repeat identical tool arguments, reference a repetition dimension alongside the options map.

Run the guided example with an accessible Mt-KaHyPar checkout and METIS graph directory:

```bash
nextflow run workflows/prototype_dag.nf \
    --experiment dag-revision-comparison.yaml \
    --repository /path/to/mt-kahypar --graph_dir /path/to/graphs
```

The guided workflow publishes `runs_<experiment name>.sqlite` with an `experiments` table and one table per stage. The workflow supplies the experiment row and registers each stage's metadata as a table.

A table's identity defaults to its SQL name. Supply `identity` to use a stage ID or another stable key. Declare reference columns before inserting rows. In `addRow(key, foreignKeys, data)`, reference values are original row keys and data values are typed scalars.

```groovy
def builds = new database.Table(name: 'mt_kahypar_builds', identity: 'build')
def runs = new database.Table(name: 'mt_kahypar_runs').references('build_id', builds.identity)
runs.addRow('trial-a', [build_id: 'revision-a'], [cut: 183])
builds.addRow('revision-a', [:], [commit_sha: 'abc123'])

def contents = database.DatabaseBuilder.build([runs, builds])
```

`contents.schema` contains SQL and `contents.rows` maps each SQL table name to iterable JSONL records. A standalone table's `createStatement()` uses the target identity as a string by default. Pass a resolver when target SQL names differ. `jsonLines()` accepts a resolver of the form `{ tableIdentity, rowKey -> integerId }` for rows with references. DatabaseBuilder supplies both resolvers.

Pipeline stages emit metadata triples `(run key, dependency keys by role, data fields)`. The partition stage includes `natural_edges_cut` for guided requests. Each workflow declares its SQL columns explicitly. For example, `.references('build_id', partitionBuild, from: 'executable')` reads the incoming `executable` dependency, resolves its key in the partitioner build table, and stores the ID in `build_id`. Omitting `from` uses the SQL column name as the incoming key.

`table.collectRows(rows)` emits the populated table when the row channel closes, including when it is empty. Mix those outputs into one channel and pass it to `WRITE_DATABASE(tables)` to materialize the schema and JSONL files and load the SQLite database. IDs follow insertion order and are local to the database. Compare runs across files using dimension choices, graph paths and revisions. Empty tables retain their ID and reference columns, and missing measurements read as NULL.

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
