include { LOAD_SQLITE_DATABASE } from '../modules/load_sqlite_database.nf'

/**
 * Writes populated tables to a single SQLite database.  
 *
 * **Inputs**  
 * `tables`: Channel of populated database.Table objects.  
 *
 * **Outputs**  
 * `database`: The SQLite file with resolved references.  
 */
workflow WRITE_DATABASE {
    take:
    tables

    main:
    contents = tables.toList().map { items -> database.DatabaseBuilder.build(items) }
    schema = contents.map { db -> db.schema }.collectFile(name: 'schema.sql')
    files = contents.flatMap { db -> db.rows.entrySet().toList() }
        .flatMap { entry ->
            def filename = "${entry.key}.jsonl".toString()
            def lines = entry.value.collect { line -> [filename, line] }
            lines ?: [[filename, '']]
        }.collectFile(sort: false).toList()
    LOAD_SQLITE_DATABASE(schema, files)

    emit:
    database = LOAD_SQLITE_DATABASE.out.database
}
