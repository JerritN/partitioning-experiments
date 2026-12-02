# Compare benchmarks across revisions

Run the plain and guided experiments independently from the repository root. Set `project_path` to this repository in `machine.config` and pass the experiment filename relative to its `experiments/` directory. Choose the reference commit explicitly. It must support the configured build preset and the Mt-KaHyPar process's RESULT and partition output flags.

```bash
nextflow run workflows/benchmark_mt_kahypar.nf \
  --experiment plain-italy.yaml --mt_kahypar_revision "$REFERENCE_SHA" \
  -output-dir results/plain

nextflow run workflows/region_filter_integration.nf \
  --experiment "$GUIDED_EXPERIMENT" --mt_kahypar_revision "$CANDIDATE_SHA" \
  -output-dir results/guided

nextflow run workflows/compare_benchmarks.nf \
  --comparison comparisons/italy.yaml -output-dir results/comparison
```

The plain example requests 10 block counts and three partition seeds at one thread. Use the same graph files and cover every candidate block count, seed, epsilon, objective, preset and thread count with one plain reference run. Choose candidate experiment settings accordingly. A single reference can serve many filter seeds, filter k values and policies.

## Selecting series

In `italy.yaml`, each series names a source database and an optional `where` map of exact column values. Paths are relative to the manifest. Use separate named selections for policies in the same database, or select a whole database by omitting `where`. The `reference` field names the series against which every other series is compared.

The comparison uses Python 3 and SQLite. It matches on `graph_id`, `k` (partition blocks), `seed` (partition seed), `epsilon`, `objective`, `num_threads` and the preset in `mt_kahypar_options`. To hold other settings fixed, add shared result columns, for example `match_columns: [coarsening_use_two_hop]`. Fields outside the match key may differ. Graph identity is the recorded input path, so use identical graph contents under the same name. An empty selection, duplicate reference key, missing match value or unmatched candidate fails the comparison.

## Querying results

In `comparison.sqlite`, `runs` contains the selected source columns, the assigned series and the link to each candidate's reference. Source-only columns have NULL values in the other series. The `cut_comparisons` view adds the reference cut and paired percentage improvement. Positive values mean a smaller candidate cut. A zero reference cut yields a NULL percentage.

```sql
SELECT graph_id, k AS blocks, region_filter_k, series,
       COUNT(*) AS candidate_runs,
       COUNT(cut_improvement_pct) AS defined_percentages,
       ROUND(AVG(cut_improvement_pct), 2) AS mean_cut_improvement_pct
FROM cut_comparisons
GROUP BY graph_id, k, region_filter_k, series
ORDER BY graph_id, blocks, region_filter_k, series;
```

Use this database as the input to a sqlplot-tools template that queries `cut_comparisons`. Select or group by any other dimensions varied in the experiment when they should appear separately.
