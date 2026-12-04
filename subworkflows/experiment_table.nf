/**
 * Records the experiment execution for WRITE_SQLITE_DATABASE.  
 *
 * **Inputs**  
 * `name`, `experimentFile`: Experiment name and source YAML file.  
 * `sessionId`: Nextflow session ID used as the execution UID.  
 *
 * **Outputs**  
 * `table`: The experiments JSON Lines file.  
 */
workflow EXPERIMENT_TABLE {
    take:
    name
    experimentFile
    sessionId

    main:
    def yaml = experimentFile.getText('UTF-8')
    def row = [experiment_id: 1, execution_uid: sessionId.toString(), name: name,
        source_filename: experimentFile.name, definition_yaml: yaml]
    def experiments = channel.value(groovy.json.JsonOutput.toJson(row))
        .collectFile(name: 'experiments.jsonl', newLine: true)

    emit:
    table = experiments
}
