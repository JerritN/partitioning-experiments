/**
 * Records the experiment execution for WRITE_SQLITE_DATABASE.  
 *
 * **Inputs**  
 * `name`, `experimentFile`: Experiment name and source YAML file.  
 * `sessionId`, `revisions`: Nextflow session ID and resolved tool revision(s) in stage order.  
 *
 * **Outputs**  
 * `table`: The experiments JSON Lines file.  
 */
workflow EXPERIMENT_TABLE {
    take:
    name
    experimentFile
    sessionId
    revisions

    main:
    def yaml = experimentFile.getText('UTF-8')
    def experiments = revisions.map { commits ->
        def identity = groovy.json.JsonOutput.toJson([sessionId.toString(), experimentFile.name, yaml, commits])
        def uid = UUID.nameUUIDFromBytes(identity.getBytes('UTF-8'))
        groovy.json.JsonOutput.toJson([experiment_id: 1, execution_uid: uid.toString(),
            name: name, source_filename: experimentFile.name, definition_yaml: yaml])
    }.collectFile(name: 'experiments.jsonl', newLine: true)

    emit:
    table = experiments
}
