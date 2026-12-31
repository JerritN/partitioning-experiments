# Partitioning benchmarks

Run a benchmark from the repository root with Nextflow DSL2 and Python 3 (including sqlite3) on the task PATH. Create `machine.config` in the root. Set `params.graph_dir` to the METIS graph directory and `params.repository_dir` to the directory containing the `mt-kahypar` checkout, or pass `--graph_dir` and `--repository` when launching.

```bash
nextflow run workflows/bench_mt_kahypar.nf --experiment mt-kahypar.yaml
nextflow run workflows/bench_region_filter_integration.nf --experiment region-filter-integration.yaml
nextflow run workflows/bench_bfs_region_filter.nf --experiment bfs-region-filter.yaml
nextflow run workflows/bench_guided_coarsening.nf --experiment guided-coarsening.yaml
nextflow run workflows/bench_edge_consensus.nf --experiment edge-consensus.yaml
```

[Mt-KaHyPar](mt-kahypar.yaml) varies blocks and partition seed on one graph. [Region Filter integration](region-filter-integration.yaml) runs two filter seeds and applies both rating policies to each filter output. All five examples expect `italy.osm.graph`.

## External experiment files

`--experiment` accepts an absolute path or a path relative to the Nextflow launch directory. A bare filename is also looked up in this examples directory if it is absent from the launch directory. If a batch wrapper changes directory before invoking Nextflow, pass the absolute YAML path computed before changing directory. Graph paths in the YAML resolve against `--graph_dir`.

[Experiment definitions, results, and plot templates](https://github.com/JerritN/graph-partitioning-natural-edges) are maintained separately. Archived YAML files using an ordered stage list can be rerun with the benchmarks at [7ecbcd9](https://github.com/JerritN/partitioning-experiments/tree/7ecbcd9f8b86bbfed7d9890c6bac2152a5626226). To migrate a linear definition, put its named parameter groups under `parameters`. Preserve dimension labels and represent repetitions by referencing the repetition dimension alongside the options map.

## Experiment format

The workflow defines the dependency graph. Each YAML file supplies a name, optional dimensions, and a map of named `parameters`. All workflows use `graph` and `partition`. The two legacy Region Filter workflows also use `filter`. Their build groups `build_partitioner` and `build_filter` accept an optional `revision` input, with defaults taken from Nextflow configuration.

Each dimension is a list of labels or a map of labels to values. Use whole-value references such as `${seed}` or `${size.blocks}` in a parameter group. The workflow expands a group when it requests it, so a file can contain extra groups for other workflows. The old `stages` map is accepted as an alias. Supplying both names is an error.

A process receives one input tuple per row of its input relation. A partition-only variation therefore reuses its graph, executable and filter output.

## Guided coarsening

[Guided coarsening](guided-coarsening.yaml) generates two Voronoi partitions, detects natural edges at two margins per partition, then evaluates two policies per edge list. All eight partition runs use the same graph and build. The generator takes an explicit region count in `regions.options.num_regions`. The legacy filter's `U` also affected cut detection and has no direct equivalent here.

Both guided coarsening and edge consensus use the same `NaturalCuts` binary for two independent processes. The `regions.method` and `edges.method` fields select subcommands and default to `voronoi-regions` and `region-cuts`. Each process supplies the input and output files and passes the allocated CPU count as `--threads`. Use snake_case keys in `options` for other CLI flags. For example, `num_regions` becomes `--num-regions`.

When migrating older YAML, rename `regions.options.regions` to `regions.options.num_regions` and update any build overrides to provide `natural_cuts`. The existing `voronoi_runs.regions` column still records the requested count. Both `voronoi_runs` and `natural_edge_runs` record the selected `method`. For the earlier standalone tools and YAML, use [the pre-migration workflow](https://github.com/JerritN/partitioning-experiments/tree/d99f47d20fe5746f0b8e7ecb2f74263776cf5df7).

The workflow builds `MtKaHyPar` and `NaturalCuts` together from `params.sources.mt_kahypar`. Set `--repository` to a local checkout containing the pinned commit. The example uses the project's minimal preset with graph features enabled. To compare revisions, add a dimension and a build entry alongside the existing parameter groups. Both commits must provide the selected targets.

```yaml
dimensions:
  revision: {current: guided-coarsening, pinned: "718df6d5f3872675e30ae5f01f3ed87a6712b8ae"}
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

### Testing the NaturalCuts interfaces

Run `nextflow run tests/natural_cuts.nf --executable /path/to/NaturalCuts` from the repository root with a built executable. The test generates a small chain graph, runs the region and cut stages, and separately checks degree-two paths. The `PATHS` subworkflow accepts `(key, executable, graph, method, options)` with method `degree-two-paths`. Neither benchmark schedules path detection yet.

## Edge consensus

[Edge consensus](edge-consensus.yaml) measures how often the same undirected edge is detected across Voronoi seeds. It uses the guided-coarsening build and tool options. Leave `regions.options.seed` unset. The workflow assigns it from two dimensions.

- `member` contains consecutive integers from 1 to the largest ensemble size. `repetition` contains distinct positive integers. The seed is `(repetition - 1) * member_count + member`. Keep the member count fixed when comparing repetitions across files.
- `ensemble.size` selects the first N members of each repetition. Sizes 1, 2 and 4 reuse the same four edge lists. One count file per ensemble serves every threshold.
- `selection.fractions` lists minimum detection fractions from 0 to 1. The workflow rounds each fraction times the ensemble size up to a whole number, with a minimum of one detection. Zero gives the union and one gives the intersection. Fractions yielding the same count run once per ensemble.
- The example produces eight Voronoi runs, six ensembles, fourteen selections and twenty-eight partitions. Both policies use the same selected edges and partition seed. Add a dimension referenced by `partition.options.seed` to repeat each comparison.

The `ensemble_members` table links each ensemble to its contributing `natural_edge_runs`. Join on `selection_id` to compare partitions using the same edge set.

```sql
SELECT e.id AS ensemble, e.size, s.minimum_occurrences, e.distinct_edges,
       s.total_natural_edges, b.cut AS baseline_cut, p.cut AS guided_cut,
       100.0 * (b.cut - p.cut) / NULLIF(b.cut, 0) AS improvement_pct
FROM edge_ensembles e
JOIN edge_selections s ON s.ensemble_id = e.id
JOIN mt_kahypar_runs p ON p.selection_id = s.id
JOIN mt_kahypar_runs b USING (selection_id, seed, k)
WHERE b.rating_edge_metadata_policy = 'ignore'
  AND p.rating_edge_metadata_policy = 'natural_edge_contribute_zero'
ORDER BY e.size, e.id, s.minimum_occurrences;
```

## Composing relations

Each main workflow owns its joins and projections. A row has a key of dimension labels and a tree of values. For example, `row.key.region_seed` identifies the choice while `row.regions.options.seed` is the option passed to the generator. These can differ when a dimension maps names to values.

Use a column reference to describe a path before rows arrive. The shared subworkflows in `subworkflows/benchmark` take keyed Nextflow channels. They prepare tool calls and return keyed artifacts and metadata. The caller chooses where to put the artifacts.

```groovy
def col = new legacy.relation.Column()
def input = graphs.join(tools.fix(tool: 'natural_cuts')).join(spec.parameters('regions'))
REGIONS(input.tuples(col.executable, col.graph.file, col.regions.method, col.regions.options))
def regions = input.drop(col.executable).attach(col.regions.partition.from(REGIONS.out.partition))
```

- `spec.parameters('regions')` places the group directly under `regions`. Nested maps merge in order of increasing priority from defaults through YAML to overrides. Lists and scalars replace earlier values. Only references remaining after the merge introduce dimensions. In a workflow, use `spec.dim.size.blocks` for the YAML reference `${size.blocks}`.
- `spec.dimension('seed')` gives each choice a row keyed by its label and a column named `seed` containing the associated value. A constant group has one row with an empty key.
- `join` matches all shared labels and crosses independent dimensions. Disjoint paths can share a namespace. A duplicate leaf or a conflict between a map and a scalar fails when matching rows meet.
- `expand('tool', targets)` introduces a label for each target. `fix(tool: 'mt_kahypar')` selects that label and removes the dimension. `where` filters rows without changing their keys.
- `tuples` prepends the row key. Each channel passed to `attach` must emit exactly one keyed value per input row. Missing or duplicate keys fail the workflow.

### Projections

A bare column keeps its original path. Write `destination.from(source)` to change it. All sources read the original row, so simultaneous swaps work. The following projections both produce a nested map with `graph` and `c.v`.

```groovy
def projected = input.project(col.graph, col.c.v.from(col.a.b.v))
def equivalent = input.project(graph: col.graph, c: [v: col.a.b.v])
```

- `project` keeps just the specified fields. `select` is a shorthand for keeping existing paths. `extend` adds fields, `rename` moves them and `drop` removes them. All preserve the key. A path can identify a whole subtree.
- Expressions can include lists, maps, literal strings, references and closures such as `col.count.from { row -> row.files.size() }`. Use `col['segments']` for a name reserved by the reference object. Use `row[col.graph.file]` for checked lookup inside a closure.
- Duplicate or overlapping destinations such as `col.a` and `col.a.b` fail immediately. The library checks source paths against the actual rows as they arrive. Treat nested values as read-only when writing closures.

### Grouping

To gather edge files from a subset of seeds, specify which paths to collect.

```groovy
def ensembles = edges.join(spec.dimension('size'))
    .where { row -> row.key.seed <= row.size }
    .collectOver('seed', col.edges.file)
    .join(graphs)
```

This assumes numeric seeds starting at one and graphs independent of the seed. Each remaining assignment with at least one match gets a list at `edges.file` ordered by seed. Collecting `col.edges` instead gives a list of complete maps at `edges`. With no paths, each top-level column becomes a list. Grouping waits for the upstream channel to close.

`database.RelationTable` pairs an input relation's dimensions with its keyed metadata channel. Each `references` call projects the key onto the parent table's dimensions. For a membership table, pass the relation before grouping and omit the metadata channel. Each row then records its references and dimension choices. For metadata already present in a relation, use column references, expressions or constants in `fields`.

```groovy
def ensembleTable = new database.RelationTable('edge_ensembles', ensembles)
    .fields(size: col.ensemble.size, distinct_edges: { row -> util.FileUtils.countRows(row.ensemble.counts) })
def memberTable = new database.RelationTable('ensemble_members', members)
    .references('ensemble_id', ensembleTable)
    .references('edge_run_id', edgeTable)
```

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
