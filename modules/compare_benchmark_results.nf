/**
 * Collects named series and pairs candidate runs with a reference in SQLite.  
 *
 * **Inputs**  
 * `databases`: Ordered list of SQLite databases containing a runs table.  
 * `settings`: JSON comparison settings with zero-based database indices.  
 * `script_file`: Comparison script, executed using Python 3.  
 *
 * **Outputs**  
 * `database`: SQLite database with runs and a cut_comparisons view.  
 */
process COMPARE_BENCHMARK_RESULTS {
    input:
    path databases, stageAs: 'source????/*', arity: '1..*'
    val settings
    path script_file, stageAs: 'compare_benchmarks.py'

    output:
    path 'comparison.sqlite', emit: database

    script:
    new util.CommandBuilder('python3')
        .add(script_file, settings)
        .addAll(databases)
        .build()
}
