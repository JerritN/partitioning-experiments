include { EXTRACT_BFS } from '../../modules/extract_bfs.nf'

/** Extract one subgraph per (key, graph, target weight, options). */
workflow EXTRACT {
    take:
    requests

    main:
    EXTRACT_BFS(requests.map { key, graph, target, opts -> tuple(key, graph, [], target, opts) })

    emit:
    graph = EXTRACT_BFS.out.graph.map { key, _target, graph -> tuple(key, graph) }
    metadata = EXTRACT_BFS.out.summary.map { key, _target, summary ->
        tuple(key, new groovy.json.JsonSlurper().parseText(summary.text))
    }
}
