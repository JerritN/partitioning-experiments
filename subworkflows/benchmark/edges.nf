include { NATURAL_EDGES_FROM_REGIONS } from '../../modules/natural_edges_from_regions.nf'

/** Detect natural edges for (key, executable, graph, Voronoi partition, options). */
workflow EDGES {
    take:
    requests

    main:
    NATURAL_EDGES_FROM_REGIONS(requests)
    completed = requests.join(NATURAL_EDGES_FROM_REGIONS.out.edges, failOnDuplicate: true, failOnMismatch: true)

    emit:
    edges = NATURAL_EDGES_FROM_REGIONS.out.edges
    metadata = completed.map { key, _exe, _graph, _regions, opts, pairs ->
        tuple(key, [terminal_fraction: opts.terminal_fraction, margin: opts.margin,
            options: util.SqlPlotResult.sortedJson(opts), total_natural_edges: util.FileUtils.countRows(pairs)])
    }
}
