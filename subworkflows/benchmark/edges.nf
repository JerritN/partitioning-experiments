include { DETECT_FROM_REGIONS } from '../../modules/natural_cuts/detect_from_regions.nf'

/** Detect natural edges for (key, executable, graph, partition, method, options). */
workflow EDGES {
    take:
    requests

    main:
    DETECT_FROM_REGIONS(requests)
    completed = requests.join(DETECT_FROM_REGIONS.out.edges, failOnDuplicate: true, failOnMismatch: true)

    emit:
    edges = DETECT_FROM_REGIONS.out.edges
    metadata = completed.map { key, _exe, _graph, _regions, method, opts, pairs ->
        tuple(key, [method: method, terminal_fraction: opts.terminal_fraction, margin: opts.margin,
            options: util.SqlPlotResult.sortedJson(opts), total_natural_edges: util.FileUtils.countRows(pairs)])
    }
}
