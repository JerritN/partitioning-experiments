package database

/** Assemble a database from channels that each emit one already prepared Table. */
class DatabaseBuilder {
    static Map build(List tableChannels) {
        assert tableChannels : 'Provide at least one prepared table'
        def prepared = tableChannels.inject(nextflow.Channel.empty()) { all, tables -> all.mix(tables) }
        def indexes = prepared.toList().map { tables ->
            def byName = tables.collectEntries { table -> [(table.name): table.index] }
            assert byName.size() == tables.size() : "Duplicate table name among ${tables*.name}"
            tables.each { table ->
                def unknown = table.foreignTables.values().toSet() - byName.keySet()
                assert unknown.isEmpty() : "Unknown target tables in ${table.name}: ${unknown}"
            }
            byName
        }
        def schema = prepared.map { table -> table.schema }
            .collectFile(name: 'schema.sql', sort: true, newLine: true)
        def files = prepared.combine(indexes).flatMap { table, targets ->
            def filename = "${table.name}.jsonl".toString()
            def lines = table.writeRows(targets)
            // An empty table still needs a zero-byte JSONL file for the loader.
            (lines ?: ['']).collect { line -> [filename, line] }
        }.collectFile(sort: false).toList()
        [schema: schema, tables: files]
    }
}
