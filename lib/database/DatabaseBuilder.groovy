package database

import nextflow.Channel

/** Connect table-local indexes, then hand the generated schema and data files to SQLite. */
class DatabaseBuilder {
    private final Map<String, Table> tables = [:]

    void table(String name, Table table) {
        assert name ==~ /[a-z][a-z0-9_]*/ && !name.startsWith('sqlite_') : "Invalid table name: ${name}"
        assert !tables.containsKey(name) : "Duplicate table: ${name}"
        tables[name] = table
    }

    Map build() {
        assert tables : 'Register at least one table'
        tables.each { name, table ->
            def unknown = table.foreignTables.values().toSet() - tables.keySet()
            assert unknown.isEmpty() : "Unknown target tables in ${name}: ${unknown}"
        }
        def prepared = tables.collectEntries { name, table -> [(name): table.prepare(name)] }
        def statements = Channel.empty()
        def files = Channel.empty()
        tables.each { name, table ->
            def indexes = Channel.value([:])
            table.foreignTables.values().toSet().each { target ->
                indexes = indexes.combine(prepared[target].map { state -> [(target): state.index] })
                    .map { existing, next -> existing + next }
            }
            statements = statements.mix(prepared[name].map { state -> state.schema })
            files = files.mix(table.writeRows(name, prepared[name], indexes))
        }
        [schema: statements.collectFile(name: 'schema.sql', sort: true, newLine: true), tables: files.toList()]
    }
}
