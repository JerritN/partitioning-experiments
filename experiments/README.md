# Linear experiment files

Pass a standalone YAML document with `--experiment`. Machine settings such as graph directories, compiler settings and tool revisions still come from Nextflow configuration or command-line flags. From the repository root, with your machine configuration and Python 3 (including sqlite3) on the task PATH, run the [Luxembourg example](luxembourg-rating-policies.yaml):

```bash
nextflow run workflows/bench_region_filter_integration.nf \
  --experiment luxembourg-rating-policies.yaml \
  --graph_dir "$HOME/data" \
  -output-dir results/luxembourg-rating-policies
```

The example runs one RegionFilter run and shares its output across four rating policies with five Mt-KaHyPar runs each.

## Defining experiments

Give the experiment a `name` and list its `stages` in execution order. Each stage has a `tool`, an optional descriptive `id`, and an optional `inputs` map. Stage positions identify calls, so a chain can use a tool more than once. IDs supplied explicitly must be unique.

Declare alternatives under `dimensions`. A list of scalar values uses each value as its own label. A map gives each choice an explicit label and value. Use a record as the value to couple different settings across tools:

```yaml
dimensions:
  size:
    small: {filter_k: 4, blocks: 8}
    large: {filter_k: 8, blocks: 16}
  policy: [ignore, skip_natural_edge]
  run: [1, 2, 3]
```

Reference a dimension in a stage input with `${policy}` or a record field with `${size.filter_k}`. Put the reference in quotes when writing inline YAML maps. The reference occupies the whole value and preserves its type, including inside lists or nested maps. Supply literal options directly. For the example above, bind the filter's `k` to `${size.filter_k}` and the partitioner's `blocks` to `${size.blocks}` to keep the two settings paired.

A dimension expands the first time a stage references it or lists it under `vary`. Later stages inherit that choice. Independent dimensions form a cross product. For three partition runs per filter output, add `vary: [run]` to the partition stage. For three independently repeated filter outputs, move it to the filter stage. For three partition runs under *each* repeated filter, declare two repetition dimensions and introduce one at each stage. Repetitions leave tool options, including seeds, as specified.

Optional `selections` restrict which combinations run. Each entry matches choice labels, omitted dimensions are unrestricted, and overlapping entries contribute a run only once. For the dimensions above:

```yaml
selections:
  - {size: small}
  - {policy: ignore}
```

This runs both policies for the small size and only `ignore` for the large size. With a single graph and three partition repetitions, it creates two filter calls and nine partition calls.

## Plan contract

The workflow reads the experiment in three steps:

```groovy
def document = experiment.ExperimentFile.read(path)
def definition = experiment.ExperimentParser.parse(document)
def plan = experiment.ExperimentPlanner.plan(definition)
plan.verifyStageSequence(['metis_graph', 'region_filter', 'mt_kahypar'])
```

`ExperimentFile` decodes YAML. `ExperimentParser` translates shorthand choices and reference strings into an `ExperimentDefinition` containing ordered `StageDefinition` objects. References in their input templates are `DimensionReference` values. Code can also construct these definitions directly using normalized choice maps. Definitions hold data, including each stage’s explicit `vary` list. The parser checks document shape, identifier syntax and choice label types. The planner checks selection labels before expansion, verifies explicit IDs and dimension use as it visits each stage, and reports unused dimensions after the last stage. Record fields are resolved only for selected choices.

`ExperimentPlanner` expands that definition into an `Experiment` with a name and ordered `stages`. Each `PlannedStage` contains `PlannedRun` objects. Planning works entirely in memory. The workflow validates the supported stage sequence and adapts each run’s inputs to process requests.

Each planned stage has `tool`, `id` (defaults to the tool name), and `runs`. Each run contains resolved `inputs`, inherited and newly bound choice labels in `choices`, an opaque `key`, and the immediate predecessor's `parentKey` (null for the first stage). Pass keys directly to Nextflow tuples and use them for equality and joins. Read dimension labels from the run’s `choices` field. Each upstream run appears once even when several children share it. The executing workflow connects named inputs and resolves graph paths before launching tools.

## Plain Mt-KaHyPar benchmarks

Use `workflows/bench_mt_kahypar.nf` for a `metis_graph → mt_kahypar` experiment. It builds the requested Mt-KaHyPar revision and records its resolved commit and requested options. See the [plain Italy experiment](plain-italy.yaml).

```bash
nextflow run workflows/bench_mt_kahypar.nf --experiment plain-italy.yaml --mt_kahypar_revision "$REFERENCE_SHA" -output-dir results/plain
```

## Connecting planned stages in a workflow

Declare the input shape once per stage, for example `graphStage.checkInputs(required: [path: String])` or `partitionStage.checkInputs(optional: [options: Map])`. These checks apply to every resolved run. The workflow supplies defaults and reads the fields through `run.inputs`.

Pass a channel of keyed tuples such as `(parentKey, graph, edges)` to `partitionStage.withParentOutput(filteredGraphs)`. It replaces the first element with the child run and preserves the remaining fields, yielding `(plannedChildRun, graph, edges)` in this example. Each child receives its parent's output once, including when several partition seeds share one filter run. Form the process request in the following `.map` using the child's opaque key. For a compound upstream key use `partitionStage.withParentOutput(filteredGraphs) { key -> key.run }`. Missing required parents and duplicate outputs are errors. An unused parent may emit an output.


## Benchmark outputs

Both workflows publish the original YAML file and `runs_<experiment-name>.sqlite` under `<output-dir>/<experiment-filename>/`.

| Table | One row per | Direct references |
| --- | --- | --- |
| `experiments` | Execution, with `experiment_id`, `execution_uid`, `name`, `source_filename` and the original `definition_yaml` | |
| `graphs` | Distinct declared METIS path (`graph_id`), with `node_count` and undirected `edge_count` from the input header | |
| `mt_kahypar_runs` | Standalone partition | `experiment_id`, `graph_id` |
| `region_filter_runs` | Filter execution | `experiment_id`, `graph_id` |
| `region_filter_partition_runs` | Partition using a filter output | `filter_run_id` |

Graph identity uses the path exactly as declared in the YAML. Paths relative to `graph_dir` are portable between machines. Use the same graph contents under that path when comparing databases. Both workflows write the shared tables and their own run tables. Each stage still records its selected dimensions, revision and requested options. Partition metrics come from the tool's RESULT record.

Each exported database has one local `experiment_id` (1). The execution UID uses the Nextflow session ID, YAML filename and contents, and resolved tool revision(s). A fresh session gets a new UID; resuming the same session with the same definition and revisions preserves it. Local integer IDs, including guided run IDs, only identify rows within a database. A future importer must remap these IDs and their references when combining files. The generic SQLite writer records these logical references as ordinary columns.

To measure the fraction of graph edges marked by the filter, average over the filter executions:

```sql
SELECT f.graph_id, f.region_filter_k, COUNT(*) AS filters,
       AVG(100.0 * f.total_natural_edges / NULLIF(g.edge_count, 0)) AS mean_pct_marked
FROM region_filter_runs f JOIN graphs g USING (graph_id)
GROUP BY f.graph_id, f.region_filter_k;
```

To measure how many marked edges each partition cuts, join to its parent filter:

```sql
SELECT f.graph_id, p.k AS blocks, f.region_filter_k,
       AVG(100.0 * p.natural_edges_cut / NULLIF(f.total_natural_edges, 0)) AS mean_pct_cut
FROM region_filter_partition_runs p JOIN region_filter_runs f USING (filter_run_id)
GROUP BY f.graph_id, f.region_filter_k, p.k;
```

The [plot examples](../plots/) use the new tables. The plain-versus-guided comparison matches graph, blocks, partition seed, epsilon, objective and preset across executions. Supply one reference per match; its thread count may differ from the guided run. Older databases with `runs`, `partition_runs` or `filter_runs` use the queries from their schema revision.

Other workflows can call `WRITE_SQLITE_DATABASE` once with a collection of named `<table>.jsonl` files. Supply one nonempty JSON object of scalar values per row and at least one row per table. The writer inspects every row for columns, binds values in a transaction, and uses NULL for missing fields. JSON strings remain text; booleans and integers use INTEGER and floating-point values use REAL. Mixed numeric columns use REAL and mixed text/numeric columns use TEXT. Serialize nested options to a JSON string when they should occupy one TEXT column. The writer creates data tables only.
