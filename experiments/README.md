# Partitioning benchmarks

Run a benchmark from the repository root with Nextflow DSL2 and Python 3 (including sqlite3) on the task PATH. Create `machine.config` in the root. Set `params.graph_dir` to the METIS graph directory and `params.repository_dir` to the directory containing the `mt-kahypar` checkout, or pass `--graph_dir` and `--repository` when launching.

```bash
nextflow run workflows/bench_mt_kahypar.nf --experiment mt-kahypar.yaml
nextflow run workflows/bench_region_filter_integration.nf --experiment region-filter-integration.yaml
nextflow run workflows/bench_bfs_region_filter.nf --experiment bfs-region-filter.yaml
nextflow run workflows/bench_guided_coarsening.nf --experiment guided-coarsening.yaml
```

[Mt-KaHyPar](mt-kahypar.yaml) varies blocks and partition seed on one graph. [Region Filter integration](region-filter-integration.yaml) runs two filter seeds and applies both rating policies to each filter output. All four examples expect `italy.osm.graph`.

## External experiment files

`--experiment` accepts an absolute path or a path relative to the Nextflow launch directory. A bare filename is also looked up in this examples directory if it is absent from the launch directory. If a batch wrapper changes directory before invoking Nextflow, pass the absolute YAML path computed before changing directory. Graph paths in the YAML resolve against `--graph_dir`.

[Experiment definitions, results, and plot templates](https://github.com/JerritN/graph-partitioning-natural-edges) are maintained separately. Archived YAML files using an ordered stage list can be rerun with the benchmarks at [7ecbcd9](https://github.com/JerritN/partitioning-experiments/tree/7ecbcd9f8b86bbfed7d9890c6bac2152a5626226). To migrate a linear definition, put its named parameter groups under `parameters`. Preserve dimension labels and represent repetitions by referencing the repetition dimension alongside the options map.

## Experiment format

The workflow defines the dependency graph. Each YAML file supplies a name, optional dimensions, and a map of named `parameters`. All workflows use `graph` and `partition`. The two legacy Region Filter workflows also use `filter`. Their build groups `build_partitioner` and `build_filter` accept an optional `revision` input, with defaults taken from Nextflow configuration.

Each dimension is a list of labels or a map of labels to values. Use whole-value references such as `${seed}` or `${size.blocks}` in a parameter group. The workflow expands a group when it requests it, so a file can contain extra groups for other workflows. The old `stages` map is accepted as an alias. Supplying both names is an error.

A process receives one input tuple per row of its input relation. A partition-only variation therefore reuses its graph, executable and filter output.

## Guided coarsening

[Guided coarsening](guided-coarsening.yaml) generates two Voronoi partitions, detects natural edges at two margins per partition, then evaluates two policies per edge list. All eight partition runs use the same graph and build. The generator takes an explicit region count in `regions.options.regions`. The legacy filter's `U` also affected cut detection and has no direct equivalent here.

The workflow builds the three selected tools together from `params.sources.mt_kahypar`. Set `--repository` to a local checkout containing the pinned commit. The example uses the project's minimal preset with graph features enabled. To compare revisions, add a dimension and a build entry alongside the existing parameter groups. Both commits must provide the selected targets.

```yaml
dimensions:
  revision: {current: guided-coarsening, previous: "guided-coarsening~1"}
parameters:
  build:
    revision: "${revision}"
    definitions: {KAHYPAR_DOWNLOAD_TBB: true}
```

The optional build snippet enables CMake's TBB download for machines without TBB development files. The YAML may also change the preset, definitions and tool mappings. The workflow supplies the local repository and build threads. Each build has one `builds` row recording its requested revision, commit, selected tools, repository and CMake options. Use the foreign keys to compare policies on the same detected edges.

```sql
SELECT b.commit_sha, r.seed AS region_seed, r.regions, e.margin,
       p.rating_edge_metadata_policy, p.cut, p.natural_edges_cut, e.total_natural_edges
FROM mt_kahypar_runs AS p
JOIN natural_edge_runs AS e ON e.id = p.edge_run_id
JOIN voronoi_runs AS r ON r.id = e.region_run_id
JOIN builds AS b ON b.id = p.build_id;
```

## Composing relations

Each workflow owns its intermediate relations. A relation describes its dimensions and columns and carries a Nextflow channel of rows. The row key is a map of dimension labels. Column names such as `regions.partition` are literal strings. Use `row.key.seed` to read a label and `row['regions.partition']` to read a column.

```groovy
def input = graphs.join(tools.fix(tool: 'voronoi_regions'))
    .join(spec.parameters('regions'))
    .withColumn('regions.options') { row -> row['regions.params'].options }

VORONOI_REGIONS_GENERATOR(input.tuples('build.executable', 'graph.file', 'regions.options'))

def regions = input.drop('build.executable')
    .extend('regions.partition': VORONOI_REGIONS_GENERATOR.out.partition)
```

- `spec.parameters('regions')` creates a `regions.params` column. Nested maps merge in order of increasing priority from `defaults` through YAML to `overrides`. Lists and scalar values replace earlier values. Only references remaining after the merge introduce dimensions. Use `spec.ref('size', 'blocks')` for workflow-defined references.
- `spec.dimension('seed')` gives each choice a row keyed by its label and a column named `seed` containing the associated value. A constant group has one row with an empty key.
- `join` matches all shared dimension labels and crosses independent dimensions. Use `select`, `drop` or `rename` to resolve duplicate columns explicitly. These operations preserve all dimensions.
- `where` filters rows. `fix(tool: 'mt_kahypar')` also removes the fixed dimension. The build workflow explicitly lists targets, then `expand` introduces a tool dimension for its executable outputs.
- `tuples` prepends the row key to the requested columns. For custom inputs use `rows.map`. Each channel passed to `extend` must emit exactly one keyed value per input row. Missing or duplicate keys fail the workflow.
- `collectOver` removes one dimension and collects each selected column into a list ordered by the removed label. It waits for the upstream channel to close. Rejoin shared data such as graph files after grouping.

For example, to group edge files for an ensemble with numeric seed labels and a new dimension named `size`:

```groovy
def ensembles = edges.join(spec.dimension('size'))
    .where { row -> row.key.seed <= row['size'] }
    .select('edges.file')
    .collectOver('seed')
    .join(graphs)
```

This example assumes seeds numbered from one and a graph relation independent of the seed. The grouped relation has one row per remaining assignment with at least one match. Database helpers in `workflows/lib/benchmark.nf` recover single-parent foreign keys by projecting a row key onto the referenced relation's dimensions. A grouped result with multiple contributing parents would need a separate membership table.

## Results

Each benchmark publishes `runs_<experiment name>.sqlite`. The experiments table stores the source YAML. Graphs, builds and runs have database-local IDs. To compare independent executions, use paths, dimension choices and resolved commits.

The three original benchmarks write `graphs`, `mt_kahypar_builds`, and `mt_kahypar_runs`. Legacy Region Filter runs also write `region_filter_builds` and `region_filter_runs`. Each partition references the whole graph or the BFS extraction it consumed, and its partitioner build. A legacy guided partition additionally references its filter run and records `natural_edges_cut`. For the whole-graph integration workflow:

```sql
SELECT g.path, b.commit_sha, p.cut, p.natural_edges_cut, f.total_natural_edges
FROM mt_kahypar_runs AS p
JOIN graphs AS g ON g.id = p.graph_id
JOIN mt_kahypar_builds AS b ON b.id = p.build_id
JOIN region_filter_runs AS f ON f.id = p.filter_run_id;
```

## Subgraph size and region size

The [BFS example](bfs-region-filter.yaml) extracts two target weights for each of two seeds from the same road graph. A fixed extraction seed reuses the start vertex and traversal order, giving nested subgraphs. On an unweighted graph the target counts vertices. If a chosen component cannot reach a target, extraction fails; use a different seed or set an explicit 1-based `center` in `extract.options`.

Each of the four extracts is filtered at three `U` values. Each filter output feeds a matched pair of one-thread partitions using the same partition seed and block count. The example produces 4 extraction, 12 filter, and 24 partition rows. The benchmark writes its SQLite database to the usual results directory.

In this workflow `graphs` describes the source graph. The `bfs_extractions` table links to it through `graph_id` and records the actual center, seed, target and achieved weight, vertex and edge counts, boundary counts and radius. Both downstream run tables have an `extraction_id` pointing to the subgraph they used. For the bundled example, pair policies within a filter run:

```sql
SELECT e.seed, e.achieved_weight, f.region_filter_u,
       b.cut AS baseline_cut, p.cut AS guided_cut,
       100.0 * (b.cut - p.cut) / NULLIF(b.cut, 0) AS improvement_pct
FROM mt_kahypar_runs AS p
JOIN mt_kahypar_runs AS b USING (filter_run_id, build_id, seed, k)
JOIN region_filter_runs AS f ON f.id = p.filter_run_id
JOIN bfs_extractions AS e ON e.id = f.extraction_id
WHERE b.rating_edge_metadata_policy = 'ignore'
  AND p.rating_edge_metadata_policy = 'natural_edge_contribute_zero'
ORDER BY e.seed, e.achieved_weight, f.region_filter_u;
```
