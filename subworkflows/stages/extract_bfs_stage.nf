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
    extractionInputs = requests.map { run, inputs ->
        tuple(run.key, inputs.graph[0], [], run.inputs.target_weight, run.inputs.getOrDefault('options', [:]))
    }
    EXTRACT_BFS(extractionInputs)
    runs = requests.map { run, _inputs -> tuple(run.key, run) }

    emit:
    graph = EXTRACT_BFS.out.graph.map { key, _target, graphFile -> tuple(key, graphFile) }
    rows = runs.join(EXTRACT_BFS.out.summary, failOnDuplicate: true, failOnMismatch: true)
        .map { _key, run, _target, summary ->
            run.metadataRow(new groovy.json.JsonSlurper().parseText(summary.text))
        }
}
