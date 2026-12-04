/**
 * Records the experiment execution and the distinct METIS inputs used by its graph stage.  
 *
 * **Inputs**  
 * `name`, `sourceName`, `yaml`: Experiment name, source filename and original YAML text.  
 * `sessionId`, `revisions`: Nextflow session ID and one ordered tuple of resolved tool commits.  
 * `graphStage`, `graphFiles`: Planned graph stage and validated files indexed by run key.  
 *
 * **Outputs**  
 * `tables`: The experiments and graphs JSON Lines files for WRITE_SQLITE_DATABASE.  
 */
workflow BENCHMARK_INPUT_TABLES {
    take:
    name
    sourceName
    yaml
    sessionId
    revisions
    graphStage
    graphFiles

    main:
    def experiments = revisions.map { commits ->
        def identity = groovy.json.JsonOutput.toJson([sessionId.toString(), sourceName, yaml, commits])
        def uid = UUID.nameUUIDFromBytes(identity.getBytes('UTF-8'))
        groovy.json.JsonOutput.toJson([experiment_id: 1, execution_uid: uid.toString(),
            name: name, source_filename: sourceName, definition_yaml: yaml])
    }.collectFile(name: 'experiments.jsonl', newLine: true)

    def inputs = graphStage.runs.collectEntries { run -> [(run.inputs.path): graphFiles[run.key]] }
    def graphs = channel.fromList(inputs.keySet().toList()).map { id ->
        groovy.json.JsonOutput.toJson([graph_id: id] + util.FileUtils.metisCounts(inputs[id]))
    }.collectFile(name: 'graphs.jsonl', newLine: true, sort: true)

    emit:
    tables = experiments.mix(graphs)
}
