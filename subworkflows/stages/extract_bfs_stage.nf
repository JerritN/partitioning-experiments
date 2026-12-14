include { EXTRACT_BFS } from '../../modules/extract_bfs.nf'

/**
 * Extracts a connected subgraph for each requested target weight.  
 *
 * **Inputs**  
 * `requests`: Resolved graph role and run inputs `target_weight` and optional `options` (seed, center).  
 *
 * **Outputs**  
 * `graph`: (extraction key, extracted METIS file).  
 * `rows`: (extraction key, references, extraction statistics).  
 */
workflow EXTRACT_BFS_STAGE {
    take:
    requests

    main:
    extractionInputs = requests.map { request ->
        tuple(request.key, request.inputs.graph, [], request.parameters.target_weight, request.parameters.getOrDefault('options', [:]))
    }
    EXTRACT_BFS(extractionInputs)
    runs = requests.map { request -> tuple(request.key, request) }

    emit:
    graph = EXTRACT_BFS.out.graph.map { key, _target, graphFile -> tuple(key, graphFile) }
    rows = runs.join(EXTRACT_BFS.out.summary, failOnDuplicate: true, failOnMismatch: true)
        .map { _key, request, _target, summary ->
            request.metadataRow(new groovy.json.JsonSlurper().parseText(summary.text))
        }
}
