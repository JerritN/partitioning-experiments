include { VORONOI_REGIONS_GENERATOR } from '../../modules/voronoi_regions_generator.nf'

/** Generate Voronoi regions for (key, executable, graph, options). */
workflow REGIONS {
    take:
    requests

    main:
    VORONOI_REGIONS_GENERATOR(requests)

    emit:
    partition = VORONOI_REGIONS_GENERATOR.out.partition
    metadata = requests.map { key, _exe, _graph, opts ->
        tuple(key, [regions: opts.regions, seed: opts.seed, lloyd_iterations: opts.lloyd_iterations,
            options: util.SqlPlotResult.sortedJson(opts)])
    }
}
