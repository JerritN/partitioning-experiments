package database

import groovy.json.JsonOutput
import groovy.transform.TupleConstructor

/** Collected rows, their local IDs and the SQL definition inferred by TableBuilder. */
@TupleConstructor
class Table {
    final String name
    final List entries
    final Map index
    final Map foreignTables
    final String schema

    /** Emit this table's JSONL records after resolving its reference columns. */
    List<String> writeRows(Map indexes) {
        entries.collect { key, fields ->
            def row = [id: index[key]] + fields
            foreignTables.each { column, target ->
                def id = indexes[target][fields[column]]
                assert id != null : "Unknown ${target} key ${fields[column]} at ${name}[${key}].${column}"
                row[column] = id
            }
            JsonOutput.toJson(row) + '\n'
        }
    }
}
