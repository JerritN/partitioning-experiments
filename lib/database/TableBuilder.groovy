package database

/** Emits one fully indexed Table when the input channel closes, including for empty input. */
class TableBuilder {
    static def build(String name, rows, Map foreignTables = [:]) {
        assert name ==~ /[a-z][a-z0-9_]*/ && !name.startsWith('sqlite_') : "Invalid table name: ${name}"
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
            new Table(name, entries, index, foreignTables, schema(name, types, foreignTables))
        }
    }

    private static String schema(String name, Map types, Map foreignTables) {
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
