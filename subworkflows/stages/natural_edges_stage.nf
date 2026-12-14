include { NATURAL_EDGES_FROM_REGIONS } from '../../modules/natural_edges_from_regions.nf'

/**
 * **Inputs**
 * `requests`: Graph, partition and executable roles with optional detection options.
 *
 * **Outputs**
 * `edges`, `tool_log`: (run key, file).
 * `rows`: (run key, references, detection parameters and natural edge count).
 */
workflow NATURAL_EDGES_STAGE {
    take:
    requests

    main:
    NATURAL_EDGES_FROM_REGIONS(requests.map { request ->
        tuple(request.key, request.inputs.executable, request.inputs.graph, request.inputs.partition,
            request.parameters.getOrDefault('options', [:]))
    })
    metadata = requests.map { request -> tuple(request.key, request) }
        .join(NATURAL_EDGES_FROM_REGIONS.out.edges, failOnDuplicate: true, failOnMismatch: true)
        .map { _key, request, edges ->
            def opts = request.parameters.getOrDefault('options', [:])
            request.metadataRow([terminal_fraction: opts.terminal_fraction, margin: opts.margin,
                options: util.SqlPlotResult.sortedJson(opts), total_natural_edges: util.FileUtils.countRows(edges)])
        }

    emit:
    edges = NATURAL_EDGES_FROM_REGIONS.out.edges
    tool_log = NATURAL_EDGES_FROM_REGIONS.out.log
    rows = metadata
}
