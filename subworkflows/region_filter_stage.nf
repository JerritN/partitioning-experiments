include { REGION_FILTER } from '../modules/region_filter.nf'
include { TAKE_COLUMNS } from '../modules/take_columns.nf'

/**
 * Extracts natural edges and records each filter run.  
 *
 * **Inputs**  
 * `requests`, `ids`: Resolved graph and executable roles, and database IDs by run key.  
 *
 * **Outputs**  
 * `edges`: (filter key, edge file).  
 * `table`: The region_filter_runs JSON Lines file.  
 */
workflow REGION_FILTER_STAGE {
    take:
    requests
    ids

    main:
    REGION_FILTER(requests.map { run, inputs ->
        tuple(run.key, inputs.executable[1], inputs.graph[1], run.inputs.getOrDefault('options', [:]))
    })
    TAKE_COLUMNS(REGION_FILTER.out.cut_edges, [1, 2])
    edges = TAKE_COLUMNS.out.output
    metadata = requests.map { run, inputs ->
        def opts = run.inputs.getOrDefault('options', [:])
        tuple(run.key, [filter_run_id: ids[run.key], experiment_id: 1, graph_id: inputs.graph[0],
            dimension_choices: util.SqlPlotResult.sortedJson(run.choices),
            region_filter_options: util.SqlPlotResult.sortedJson(opts), region_filter_k: opts.k,
            region_filter_u: opts.U, region_filter_commit: inputs.executable[0]])
    }
    rows = metadata.join(edges, failOnDuplicate: true, failOnMismatch: true).map { key, row, edgeFile ->
        groovy.json.JsonOutput.toJson(row + [total_natural_edges: util.FileUtils.countRows(edgeFile)])
    }.collectFile(name: 'region_filter_runs.jsonl', newLine: true, sort: true)

    emit:
    edges = edges
    table = rows
}
