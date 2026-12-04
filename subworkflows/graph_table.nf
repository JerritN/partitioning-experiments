/**
 * Records each distinct METIS input for WRITE_SQLITE_DATABASE.  
 *
 * **Inputs**  
 * `graphStage`, `graphFiles`: Planned graph stage and validated files indexed by run key.  
 *
 * **Outputs**  
 * `table`: The graphs JSON Lines file.  
 */
workflow GRAPH_TABLE {
    take:
    graphStage
    graphFiles

    main:
    def inputs = graphStage.runs.collectEntries { run -> [(run.inputs.path): graphFiles[run.key]] }
    def graphs = channel.fromList(inputs.keySet().toList()).map { id ->
        groovy.json.JsonOutput.toJson([graph_id: id] + util.FileUtils.metisCounts(inputs[id]))
    }.collectFile(name: 'graphs.jsonl', newLine: true, sort: true)

    emit:
    table = graphs
}
