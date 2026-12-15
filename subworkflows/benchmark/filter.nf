include { REGION_FILTER } from '../../modules/region_filter.nf'
include { TAKE_COLUMNS } from '../../modules/take_columns.nf'

/** Convert legacy filter output to edge pairs for (key, executable, graph, options). */
workflow FILTER {
    take:
    requests

    main:
    REGION_FILTER(requests)
    TAKE_COLUMNS(REGION_FILTER.out.cut_edges, [1, 2])
    completed = requests.join(TAKE_COLUMNS.out.output, failOnDuplicate: true, failOnMismatch: true)

    emit:
    edges = TAKE_COLUMNS.out.output
    metadata = completed.map { key, _exe, _graph, opts, pairs ->
        tuple(key, [region_filter_options: util.SqlPlotResult.sortedJson(opts), region_filter_k: opts.k,
            region_filter_u: opts.U, total_natural_edges: util.FileUtils.countRows(pairs)])
    }
}
