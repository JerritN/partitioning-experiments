package database

import groovy.json.JsonOutput
import nextflow.Channel

/** One (key, fields) channel. Only declared reference columns may contain opaque keys. */
class Table {
    final def rows
    final Map foreignTables

    Table(rows, Map foreignTables = [:]) {
        this.rows = rows
        this.foreignTables = new LinkedHashMap(foreignTables)
    }

    def prepare(String name) {
        rows.toList().map { entries ->
            def index = [:]
            def types = new TreeMap()
            entries.eachWithIndex { entry, i ->
                assert entry instanceof List && entry.size() == 2 && entry[1] instanceof Map :
                    "Expected (key, fields) in ${name}"
                def (key, fields) = entry
                assert key != null && !index.containsKey(key) : "Missing or duplicate key in ${name}: ${key}"
                index[key] = i + 1
                foreignTables.each { column, target ->
                    assert fields[column] != null : "Missing ${name}.${column} in row ${key}"
                }
                fields.each { column, value ->
                    if (!foreignTables.containsKey(column)) {
                        def observed = affinity(value)
                        types[column] = ['TEXT', 'REAL', 'INTEGER'].find { it == observed || it == types[column] } ?: ''
                    }
                }
            }
            def names = ['id'] + foreignTables.keySet().toList() + types.keySet().toList()
            assert names.every { it instanceof String && it && !it.contains('\u0000') } : "Invalid column in ${name}"
            assert names.collect { it.toLowerCase(Locale.ROOT) }.toSet().size() == names.size() :
                "Duplicate or reserved column in ${name}: ${names}"
            [entries: entries, index: index, schema: schema(name, types)]
        }
    }

    def writeRows(String name, prepared, indexes) {
        def lines = prepared.combine(indexes).flatMap { state, targets ->
            state.entries.collect { key, fields ->
                def row = [id: state.index[key]] + fields
                foreignTables.each { column, target ->
                    def id = targets[target][fields[column]]
                    assert id != null : "Unknown ${target} key ${fields[column]} at ${name}[${key}].${column}"
                    row[column] = id
                }
                JsonOutput.toJson(row) + '\n'
            }
        }
        Channel.of('').concat(lines).collectFile(name: "${name}.jsonl", sort: false)
    }

    private String schema(String name, Map types) {
        def definitions = ['id INTEGER PRIMARY KEY']
        foreignTables.each { column, target ->
            definitions << "${quote(column)} INTEGER NOT NULL REFERENCES ${quote(target)}(id)"
        }
        types.each { column, type -> definitions << (type ? "${quote(column)} ${type}" : quote(column)) }
        "CREATE TABLE ${quote(name)} (${definitions.join(', ')});"
    }

    private static String quote(String text) {
        '"' + text.replace('"', '""') + '"'
    }

    private static String affinity(value) {
        if (value == null) return ''
        if (value instanceof Boolean || value instanceof Byte || value instanceof Short ||
            value instanceof Integer || value instanceof Long) return 'INTEGER'
        if (value instanceof Float || value instanceof Double || value instanceof BigDecimal) return 'REAL'
        if (value instanceof CharSequence) return 'TEXT'
        throw new IllegalArgumentException("Expected a scalar database field, got ${value.getClass().simpleName}")
    }
}
