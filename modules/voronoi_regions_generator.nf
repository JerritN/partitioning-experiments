/**
 * Generates a Voronoi partition of a METIS graph.
 *
 * **Inputs**
 * `key`: Caller-supplied key, passed through unchanged.
 * `executable`: VoronoiRegionsGenerator executable.
 * `graph`: Input METIS graph.
 * `opts`: Region count (`regions`), optional `seed`, `lloyd_iterations` and `threads`.
 *
 * **Outputs**
 * `partition`: One region ID per vertex in input order.
 * `log`: Combined stdout and stderr.
 */
process VORONOI_REGIONS_GENERATOR {
    cache params.get('cache_voronoi_regions', true)
    cpus { opts.threads ?: 1 }

    input:
    tuple val(key), path(executable), path(graph), val(opts)

    output:
    tuple val(key), path('regions.txt'), emit: partition
    tuple val(key), path('voronoi.log'), emit: log

    script:
    def command = new util.CommandBuilder("./${executable}")
        .addFlag('--graph', graph)
        .addFlag('--partition-file', 'regions.txt')
        .addFlag('--threads', task.cpus)
        .addOptions(opts.findAll { name, _value -> name != 'threads' })
    new util.ScriptBuilder().addCommand(command, 'voronoi.log', true).build()
}
