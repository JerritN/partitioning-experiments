/**
 * Detect natural edges from a graph and a region partition. Output pairs use one-based vertex IDs.
 * method is a NaturalCuts subcommand. opts contains its scalar options.
 */
process DETECT_FROM_REGIONS {
    cache params.get('cache_natural_edges', true)
    cpus { opts.threads ?: 1 }

    input:
    tuple val(key), path(executable), path(graph), path(partition), val(method), val(opts)

    output:
    tuple val(key), path('natural_edges.txt'), emit: edges
    tuple val(key), path('natural_edges.log'), emit: log

    script:
    def command = new util.CommandBuilder("./${executable}")
        .add(method)
        .addFlag('--graph', graph)
        .addFlag('--regions', partition)
        .addFlag('--output', 'natural_edges.txt')
        .addFlag('--threads', task.cpus)
        .addOptions(opts.findAll { name, _value -> name != 'threads' })
    new util.ScriptBuilder().addCommand(command, 'natural_edges.log', true).build()
}
