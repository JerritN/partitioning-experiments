include { VORONOI_REGIONS_GENERATOR } from '../../modules/voronoi_regions_generator.nf'

/**
 * **Inputs**
 * `requests`: Graph and executable roles with Voronoi options.
 *
 * **Outputs**
 * `partition`, `tool_log`: (run key, file).
 * `rows`: (run key, references, region generation parameters).
 */
workflow VORONOI_REGIONS_STAGE {
    take:
    requests

    main:
    VORONOI_REGIONS_GENERATOR(requests.map { request ->
        tuple(request.key, request.inputs.executable, request.inputs.graph, request.parameters.options)
    })
    metadata = requests.map { request ->
        def opts = request.parameters.options
        request.metadataRow([regions: opts.regions, seed: opts.seed, lloyd_iterations: opts.lloyd_iterations,
            options: util.SqlPlotResult.sortedJson(opts)])
    }

    emit:
    partition = VORONOI_REGIONS_GENERATOR.out.partition
    tool_log = VORONOI_REGIONS_GENERATOR.out.log
    rows = metadata
}
