package database

import nextflow.Channel

/** Adapt Nextflow row channels to tables, and database contents to SQLite loader inputs. */
class TableChannels {
    static def collectRows(Table table, rows) {
        rows.reduce(table) { result, entry ->
            assert entry instanceof List && entry.size() == 3 : "Expected (key, references, data) for ${result.name}"
            result.addRow(entry[0], entry[1], entry[2])
            result
        }.ifEmpty { table }
    }

    static Map files(List channels) {
        assert channels : 'Provide at least one table channel'
        def database = channels.inject(Channel.empty()) { all, tables -> all.mix(tables) }
            .toList().map { tables -> DatabaseBuilder.build(tables) }
        def schema = database.map { it.schema }.collectFile(name: 'schema.sql')
        def files = database.flatMap { contents -> contents.rows.entrySet().toList() }
            .flatMap { entry ->
                def filename = "${entry.key}.jsonl".toString()
                def lines = entry.value.collect { line -> [filename, line] }
                lines ?: [[filename, '']]
            }.collectFile(sort: false).toList()
        [schema: schema, tables: files]
    }
}
