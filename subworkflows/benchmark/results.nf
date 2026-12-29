include { WRITE_DATABASE } from '../write_database.nf'

/** Collect the supplied relation tables and record the original experiment alongside them. */
workflow RESULTS {
    take:
    name
    source
    tables

    main:
    def session = workflow.sessionId.toString()
    def experimentTable = new database.Table(name: 'experiments')
        .text('execution_uid').text('name')
        .text('source_filename').text('definition_yaml')
    experimentTable.addRow(session, [:], [execution_uid: session, name: name,
        source_filename: source.name, definition_yaml: source.getText('UTF-8')])
    def populated = tables.inject(channel.value(experimentTable)) { stream, table -> stream.mix(table.collectRows()) }
    WRITE_DATABASE(populated)

    emit:
    result = WRITE_DATABASE.out.database.map { db -> tuple(db, name) }
}
