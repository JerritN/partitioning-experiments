include { GENERATE_REGIONS } from '../../modules/natural_cuts/generate_regions.nf'

/** Generate regions for (key, executable, graph, method, options). */
workflow REGIONS {
    take:
    requests

    main:
    GENERATE_REGIONS(requests)

    emit:
    partition = GENERATE_REGIONS.out.partition
    metadata = requests.map { key, _exe, _graph, method, opts ->
        tuple(key, [method: method, regions: opts.num_regions, seed: opts.seed, lloyd_iterations: opts.lloyd_iterations,
            options: util.SqlPlotResult.sortedJson(opts)])
    }
}
