# Plot benchmark results

Run from the repository root with a benchmark SQLite database and a path or quoted glob of self-contained sqlplot-tools LaTeX templates.

```bash
nextflow run workflows/plot_results.nf --database results/runs.sqlite --templates 'plots/*.tex' -output-dir figures
```

Each template produces a populated TeX file under `figures/`. A glob such as `'plots/**/*.tex'` preserves subdirectories below `plots/`. Choose an output directory separate from the templates. The default run requires `sqlplot-tools` with SQLite support on the task PATH. To also build PDFs, add `--render_pdf` and provide `pdflatex` with the packages used by the templates. The examples use `standalone` and `pgfplots`. You can also copy the populated TeX files to another machine and run `pdflatex two-hop-cut.tex` there.

## Example comparisons

Both templates select Italy at Region Filter k = 8 and expect a database from one experiment. Adjust the graph and filter predicates and the title for another dataset. The x-axis gives the number of partition blocks. Each bar is the mean percentage reduction in final cut over matched runs. A positive value means a smaller cut.

- `two-hop-cut.tex` compares disabling two-hop against enabling it for each rating policy.
- `rating-policy-cut.tex` compares each policy against `ignore` with two-hop enabled.

The queries match tool revisions, Region Filter options and the remaining Mt-KaHyPar options, including the seeds. They use the effective two-hop setting recorded by Mt-KaHyPar. Missing or duplicate configurations and zero baseline cuts contribute no data point. Each example uses a `%% MULTIPLOT` directive. Add another self-contained `.tex` template to select a different comparison.

## Querying multiple databases

Pass a JSON object mapping names to database paths. Paths are relative to the launch directory. Every template sees the files as `<name>.sqlite`, even when the source files share a filename.

```bash
nextflow run workflows/plot_results.nf \
  --databases '{"baseline":"results/plain/runs.sqlite","guided":"results/guided/runs.sqlite"}' \
  --templates plots/comparisons/plain-vs-guided.tex -output-dir figures
```

With `--databases`, sqlplot-tools starts with an in-memory connection. Attach the inputs needed by a template using directives such as `% SQL ATTACH DATABASE 'baseline.sqlite' AS baseline`. With `--database`, the single input is the default database and templates can query `runs` directly.

The example compares guided cuts on Italy with plain cuts at matching graph, block count, partition seed, epsilon, objective, thread count and preset. It assumes one reference per match and one guided configuration apart from the plotted dimensions and seeds. Adjust the join or filters for each experiment. Missing matches drop out of the inner join and duplicate reference matches give a candidate extra weight.
