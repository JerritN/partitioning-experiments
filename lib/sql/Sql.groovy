package sql

/** SQLite rendering for declared identifiers and already encoded scalar values. */
class Sql {
    static String header(Collection<Table> tables) {
        def statements = ['PRAGMA foreign_keys = ON;', 'BEGIN;', 'PRAGMA defer_foreign_keys = ON;']
        tables.each { statements.add(createTable(it)) }
        statements.join('\n')
    }

    private static String createTable(Table table) {
        def definitions = ['"id" INTEGER PRIMARY KEY', '"dimension_choices" TEXT NOT NULL']
        table.references.each { column, reference ->
            definitions.add("${identifier(column)} INTEGER NOT NULL REFERENCES ${identifier(reference.target.name)}(\"id\")")
        }
        table.columns.each { column, definition ->
            def required = definition.nullable ? '' : ' NOT NULL'
            definitions.add("${identifier(column)} ${definition.type.storageType}${required}")
        }
        table.uniqueConstraints.each { columns ->
            definitions.add("UNIQUE (${identifiers(columns)})")
        }
        "CREATE TABLE ${identifier(table.name)} (\n    ${definitions.join(',\n    ')}\n);"
    }

    static String insert(String name, Map row) {
        def values = row.values().collect { literal(it) }.join(', ')
        "INSERT INTO ${identifier(name)} (${identifiers(row.keySet())}) VALUES (${values});"
    }

    private static String identifiers(Collection names) {
        names.collect { identifier(it) }.join(', ')
    }

    private static String identifier(String name) {
        '"' + name.replace('"', '""') + '"'
    }

    private static String literal(Object value) {
        if (value == null) return 'NULL'
        if (value instanceof Integer || value instanceof Long ||
            (value instanceof Double && Double.isFinite(value))) return value.toString()
        if (value instanceof String) {
            if (value.contains('\u0000')) throw new IllegalArgumentException('NUL in SQL text')
            return "'" + value.replace("'", "''") + "'"
        }
        throw new IllegalArgumentException("Invalid SQL scalar: ${value.getClass().simpleName}")
    }
}
