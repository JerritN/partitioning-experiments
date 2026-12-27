/**
 * Detect paths in a graph. Each output row is a sequence of one-based vertex IDs.
 * method is a NaturalCuts subcommand. opts contains its scalar options.
 */
process DETECT_PATHS {
    cpus { opts.threads ?: 1 }

    input:
    tuple val(key), path(executable), path(graph), val(method), val(opts)

    output:
    tuple val(key), path('graph.paths'), emit: paths
    tuple val(key), path('paths.log'), emit: log

    script:
    def command = new util.CommandBuilder("./${executable}")
        .add(method)
        .addFlag('--graph', graph)
        .addFlag('--output', 'graph.paths')
        .addFlag('--threads', task.cpus)
        .addOptions(opts.findAll { name, _value -> name != 'threads' })
    new util.ScriptBuilder().addCommand(command, 'paths.log', true).build()
}
