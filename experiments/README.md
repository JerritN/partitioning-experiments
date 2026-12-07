# Partitioning benchmarks

Run either benchmark from the repository root with Nextflow DSL2 and Python 3 (including sqlite3) on the task PATH. Create `machine.config` in the root. Set `params.graph_dir` to the METIS graph directory and `params.repository_dir` to the directory containing the `mt-kahypar` checkout, or pass `--graph_dir` and `--repository` when launching.

```bash
nextflow run workflows/bench_mt_kahypar.nf --experiment mt-kahypar.yaml
nextflow run workflows/bench_region_filter_integration.nf --experiment region-filter-integration.yaml
```

[Mt-KaHyPar](mt-kahypar.yaml) varies blocks and partition seed on one graph. [Region Filter integration](region-filter-integration.yaml) runs two filter seeds and applies both rating policies to each filter output. Both examples expect `italy.osm.graph`.

## External experiment files

`--experiment` accepts an absolute path or a path relative to the Nextflow launch directory. A bare filename is also looked up in this examples directory if it is absent from the launch directory. If a batch wrapper changes directory before invoking Nextflow, pass the absolute YAML path computed before changing directory. Graph paths in the YAML resolve against `--graph_dir`.

[Experiment definitions, results, and plot templates](https://github.com/JerritN/graph-partitioning-natural-edges) are maintained separately. Archived YAML files using an ordered stage list can be rerun with the benchmarks at [7ecbcd9](https://github.com/JerritN/partitioning-experiments/tree/7ecbcd9f8b86bbfed7d9890c6bac2152a5626226). To migrate a linear definition, key its stage input maps by the names below. Preserve dimension labels and represent repetitions by referencing the repetition dimension alongside the options map.

## Experiment format

The workflow defines the dependency graph. Each YAML file supplies a name, optional dimensions, and a map of stage inputs. Both workflows use `graph` and `partition`; the guided workflow also uses `filter`. The build stages `build_partitioner` and `build_filter` accept an optional `revision` input, with defaults taken from Nextflow configuration.

Each dimension is a list of labels or a map of labels to values. Use whole-value references such as `${seed}` or `${size.blocks}` in a stage input. A stage runs once per combination of dimensions referenced by itself and its producers. A partition-only variation therefore reuses its graph, executable and filter output.

## Results

Each benchmark publishes `runs_<experiment name>.sqlite`. The experiments table stores the source YAML. Graphs, builds and runs have database-local IDs. To compare independent executions, use paths, dimension choices and resolved commits.

Both workflows write `graphs`, `mt_kahypar_builds`, and `mt_kahypar_runs`. Guided runs also write `region_filter_builds` and `region_filter_runs`. Each partition references its graph and partitioner build. A guided partition additionally references its filter run and records `natural_edges_cut`. For example:

```sql
SELECT g.path, b.commit_sha, p.cut, p.natural_edges_cut, f.total_natural_edges
FROM mt_kahypar_runs AS p
JOIN graphs AS g ON g.id = p.graph_id
JOIN mt_kahypar_builds AS b ON b.id = p.build_id
JOIN region_filter_runs AS f ON f.id = p.filter_run_id;
```
