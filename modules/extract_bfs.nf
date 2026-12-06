/**
 * Extracts nested connected induced subgraphs from an undirected METIS graph.  
 *
 * **Inputs**  
 * `key`: Caller-supplied key, passed through unchanged.  
 * `graph`: METIS graph. Edge weights, vertex sizes and all vertex weight constraints are preserved.  
 * `coords`: Optional coordinate rows in vertex order (`[]` if omitted).  
 * `targets`: List of positive target weights. Each extract stops at the first prefix reaching its target.  
 * `opts`: Optional `seed` (default 0) and `center` (original 1-based vertex ID, random by default).  
 *
 * **Outputs**  
 * `extracts`: Tuple of the key and an output directory. Each target has a numeric subdirectory containing  
 * `graph.metis`, `original-ids.txt` (line number = new ID), `summary.json` and optional `coordinates.txt`.  
 * The summary records the center, seed, target and achieved weight, hop radius, vertex and edge counts,  
 * and the boundary vertex and crossing edge counts in the original graph.  
 *
 * **Requirements**  
 * Python 3.7 or later. BFS grows in hops and accumulates the first vertex weight (1 if unweighted).  
 * All targets use the same traversal. The task fails if the center's component has insufficient weight.  
 */
process EXTRACT_BFS {
    cache params.get('cache_extract_bfs', true)

    input:
    tuple val(key), path(graph, stageAs: 'graph/*'), path(coords, stageAs: 'coords/*'), val(targets), val(opts)

    output:
    tuple val(key), path('extracts'), emit: extracts

    script:
    assert targets instanceof List && targets : 'Expected at least one target weight'
    def command = new util.CommandBuilder('python3')
        .add('-', graph)
        .addFlag('--target-weights').addAll(targets)
        .addFlag('--output-dir', 'extracts')
        .addFlagIf(coords as boolean, '--coordinates', coords)
        .addOptions(opts)
    def source = moduleDir.resolve('templates/extract_bfs.py').text
    // Include the standalone script in the task so code changes invalidate its cache.
    return command.build() + " <<'BFS_PYTHON'\n" + source + "BFS_PYTHON\n"
}
