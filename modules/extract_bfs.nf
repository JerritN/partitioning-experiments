/**
 * Extracts a connected induced subgraph from an undirected METIS graph.  
 *
 * **Inputs**  
 * `key`: Caller-supplied key, passed through unchanged.  
 * `graph`: METIS graph. Edge weights, vertex sizes and all vertex weight constraints are preserved.  
 * `coords`: Optional coordinate rows in vertex order (`[]` if omitted).  
 * `target`: Positive integer target weight. The extract stops at the first prefix reaching this weight.  
 * `opts`: Optional `seed` (default 0) and `center` (original 1-based vertex ID, random by default).  
 *
 * **Outputs**  
 * `graph`: Extracted METIS graph.  
 * `original_ids`: Original vertex IDs, one per line in new vertex order.  
 * `coords`: Coordinates in new vertex order, emitted only when coordinates were supplied.  
 * `summary`: JSON extraction statistics. Each output emits a tuple of the key, target and file.  
 * The summary records the center, seed, target and achieved weight, hop radius, vertex and edge counts,  
 * and the boundary vertex and crossing edge counts in the original graph.  
 *
 * **Requirements**  
 * Python 3.7 or later. BFS grows in hops and accumulates the first vertex weight (1 if unweighted).  
 * Calls with the same graph, seed and center follow the same traversal. The task fails if the center's component has insufficient weight.  
 */
process EXTRACT_BFS {
    cache params.get('cache_extract_bfs', true)

    input:
    tuple val(key), path(graph, stageAs: 'graph/*'), path(coords, stageAs: 'coords/*'), val(target), val(opts)

    output:
    tuple val(key), val(target), path('extract/graph.metis'), emit: graph
    tuple val(key), val(target), path('extract/original-ids.txt'), emit: original_ids
    tuple val(key), val(target), path('extract/coordinates.txt'), optional: true, emit: coords
    tuple val(key), val(target), path('extract/summary.json'), emit: summary

    script:
    def command = new util.CommandBuilder('python3')
        .add('-', graph)
        .addFlag('--target-weight', target)
        .addFlag('--output-dir', 'extract')
        .addFlagIf(coords as boolean, '--coordinates', coords)
        .addOptions(opts)
    def source = moduleDir.resolve('templates/extract_bfs.py').text
    // Include the standalone script in the task so code changes invalidate its cache.
    return command.build() + " <<'BFS_PYTHON'\n" + source + "BFS_PYTHON\n"
}
