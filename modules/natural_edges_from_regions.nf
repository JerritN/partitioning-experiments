/**
 * Detects natural edges between adjacent regions.
 *
 * **Inputs**
 * `key`: Caller-supplied key, passed through unchanged.
 * `executable`: NaturalEdgesFromRegions executable.
 * `graph`: Input METIS graph.
 * `partition`: One region ID per vertex in input order.
 * `opts`: Optional `terminal_fraction`, `margin` and `threads`.
 *
 * **Outputs**
 * `edges`: One pair of 1-based vertex IDs per natural edge.
 * `log`: Combined stdout and stderr.
 */
process NATURAL_EDGES_FROM_REGIONS {
    cache params.get('cache_natural_edges', true)
    cpus { opts.threads ?: 1 }

    input:
    tuple val(key), path(executable), path(graph), path(partition), val(opts)

    output:
    tuple val(key), path('natural_edges.txt'), emit: edges
    tuple val(key), path('natural_edges.log'), emit: log

    script:
    def command = new util.CommandBuilder("./${executable}")
        .addFlag('--graph', graph)
        .addFlag('--partition-file', partition)
        .addFlag('--natural-edges', 'natural_edges.txt')
        .addFlag('--threads', task.cpus)
        .addOptions(opts.findAll { name, _value -> name != 'threads' })
    new util.ScriptBuilder().addCommand(command, 'natural_edges.log', true).build()
}
