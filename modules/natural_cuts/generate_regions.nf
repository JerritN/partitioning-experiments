/**
 * Generate a region partition with one zero-based region ID per vertex.
 * method is a NaturalCuts subcommand. opts contains its scalar options.
 */
process GENERATE_REGIONS {
    cache params.get('cache_voronoi_regions', true)
    cpus { opts.threads ?: 1 }

    input:
    tuple val(key), path(executable), path(graph), val(method), val(opts)

    output:
    tuple val(key), path('regions.txt'), emit: partition
    tuple val(key), path('regions.log'), emit: log

    script:
    def command = new util.CommandBuilder("./${executable}")
        .add(method)
        .addFlag('--graph', graph)
        .addFlag('--output', 'regions.txt')
        .addFlag('--threads', task.cpus)
        .addOptions(opts.findAll { name, _value -> name != 'threads' })
    new util.ScriptBuilder().addCommand(command, 'regions.log', true).build()
}
