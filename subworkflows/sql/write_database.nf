include { CREATE_SQLITE } from '../../modules/create_sqlite.nf'

/**
 * Write a declared sql.Database and its source relations to SQLite.
 * Emits the database file and the SQL script used to create it.
 */
workflow WRITE_DATABASE {
    take:
    definition

    main:
    def generator = new sql.SqlGenerator(definition)
    def records = definition.tables.inject(channel.empty()) { stream, table ->
        stream.mix(table.source.tuples(table.name, table.referenceExpressions, table.columnExpressions))
    }

    // Only this consumer assigns IDs, regardless of which relation emits first.
    def inserts = records.map { key, name, refs, fields ->
        generator.insert(key, name, refs, fields)
    }
    // Wait for every insert without retaining the rows, even for empty tables.
    def footer = inserts.count().map { generator.finish() }
    def scriptFile = channel.of(generator.header)
        .concat(inserts, footer)
        .collectFile(name: 'database.sql', sort: false, newLine: true, cache: false)
    CREATE_SQLITE(scriptFile)

    emit:
    database = CREATE_SQLITE.out.database
    sql = scriptFile
}
