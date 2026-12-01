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
