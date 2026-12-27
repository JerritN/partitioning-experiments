// Run from the repository root with --executable /path/to/NaturalCuts.
include { REGIONS } from '../subworkflows/benchmark/regions.nf'
include { EDGES } from '../subworkflows/benchmark/edges.nf'
include { PATHS } from '../subworkflows/benchmark/paths.nf'

params {
    executable: String
}

process CHAIN_GRAPH {
    output:
    path 'chain.graph'

    script:
    '''
    cat > chain.graph <<'EOF'
    6 5
    2
    1 3
    2 4
    3 5
    4 6
    5
    EOF
    '''.stripIndent()
}

workflow {
    def tool = file(params.executable, checkIfExists: true)
    CHAIN_GRAPH()
    def inputs = CHAIN_GRAPH.out.map { graph -> tuple('chain', tool, graph) }

    PATHS(inputs.map { key, exe, graph -> tuple(key, exe, graph, 'degree-two-paths', [:]) })
    PATHS.out.paths.view { key, paths ->
        assert key == 'chain'
        assert paths.text.trim() in ['1 2 3 4 5 6', '6 5 4 3 2 1']
        'Degree-two paths passed'
    }
    PATHS.out.metadata.view { key, meta ->
        assert key == 'chain' && meta.method == 'degree-two-paths' && meta.total_paths == 1
        'Path metadata passed'
    }

    REGIONS(inputs.map { key, exe, graph ->
        tuple(key, exe, graph, 'voronoi-regions', [num_regions: 2, lloyd_iterations: 1, seed: 7, threads: 1])
    })
    def partitions = inputs.join(REGIONS.out.partition, failOnDuplicate: true, failOnMismatch: true)
    EDGES(partitions.map { key, exe, graph, partition ->
        def ids = partition.text.readLines()
        assert ids.size() == 6 && ids.toSet() == ['0', '1'].toSet()
        tuple(key, exe, graph, partition, 'region-cuts', [terminal_fraction: 1, margin: 0])
    })
    EDGES.out.edges.view { key, edges ->
        assert key == 'chain'
        def pairs = edges.text.readLines()
        assert pairs.size() == 1
        def nodes = pairs.first().tokenize().collect { node -> node.toInteger() }.sort()
        assert nodes.size() == 2 && nodes[0] in 1..5 && nodes[1] == nodes[0] + 1
        'Region generation and natural edge detection passed'
    }
}
