include { REGION_FILTER } from '../../modules/region_filter.nf'
include { TAKE_COLUMNS } from '../../modules/take_columns.nf'

/**
 * Extracts natural edges and records each filter run.  
 *
 * **Inputs**  
 * `requests`: Resolved graph and executable roles.  
 *
 * **Outputs**  
 * `edges`: (filter key, edge file).  
 * `rows`: (filter key, references, options and natural edge count).  
 */
workflow REGION_FILTER_STAGE {
    take:
    requests

    main:
    REGION_FILTER(requests.map { request ->
        tuple(request.key, request.inputs.executable, request.inputs.graph, request.parameters.getOrDefault('options', [:]))
    })
    TAKE_COLUMNS(REGION_FILTER.out.cut_edges, [1, 2])
    edges = TAKE_COLUMNS.out.output
    metadata = requests.map { request ->
        def opts = request.parameters.getOrDefault('options', [:])
        tuple(request.key, request, [region_filter_options: util.SqlPlotResult.sortedJson(opts), region_filter_k: opts.k,
            region_filter_u: opts.U])
    }
    rows = metadata.join(edges, failOnDuplicate: true, failOnMismatch: true).map { _key, request, row, edgeFile ->
        request.metadataRow(row + [total_natural_edges: util.FileUtils.countRows(edgeFile)])
    }

    emit:
    edges = edges
    rows = rows
}
