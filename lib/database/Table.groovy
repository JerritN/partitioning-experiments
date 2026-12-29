package database

import groovy.json.JsonOutput

/** In-memory rows with opaque keys and database-local integer IDs. */
class Table {
    final String name
    final Object identity
    private final Map columnsBySource = [:]
    private final Map targets = [:]
    private final Map ids = [:]
    private final List rows = []
    private final Map<String, ColumnDefinition> definitions = [:]
    private final List uniqueKeys = []
    // Temporary compatibility for untyped RelationTable metadata.
    private final Map inferredTypes
    private final Map spellings = [id: 'id']

    Table(Map options) {
        inferredTypes = options.inferColumns == true ? new TreeMap() : null
        name = options.name
        identity = options.getOrDefault('identity', name)
        assert name ==~ /[a-z][a-z0-9_]*/ && !name.startsWith('sqlite_') : "Invalid table name: ${name}"
        assert identity != null : "Missing identity for ${name}"
    }

    Table integer(Map options = [:], String column) { declare(column, ColumnType.INTEGER, options) }
    Table real(Map options = [:], String column) { declare(column, ColumnType.REAL, options) }
    Table text(Map options = [:], String column) { declare(column, ColumnType.TEXT, options) }
    Table 'boolean'(Map options = [:], String column) { declare(column, ColumnType.BOOLEAN, options) }
    Table json(Map options = [:], String column) { declare(column, ColumnType.JSON, options) }

    private Table declare(String column, ColumnType type, Map options) {
        assert inferredTypes == null : "Cannot mix declared and inferred columns in ${name}"
        assert rows.empty : "Declare columns before adding rows to ${name}"
        def lower = normalized(column)
        assert !spellings.containsKey(lower) : "Duplicate or reserved column: ${name}.${column}"
        definitions[column] = new ColumnDefinition(type, options)
        spellings[lower] = column
        this
    }

    /** Declare a single or composite SQLite uniqueness constraint. */
    Table unique(String... columns) {
        assert rows.empty : "Declare constraints before adding rows to ${name}"
        def key = columns.toList()
        assert key && key.toSet().size() == key.size() : "Invalid unique key for ${name}: ${key}"
        assert key.every { definitions.containsKey(it) || targets.containsKey(it) } :
            "Unknown column in unique key for ${name}: ${key}"
        assert !uniqueKeys.any { it.toSet() == key.toSet() } : "Duplicate unique key for ${name}: ${key}"
        uniqueKeys << key
        this
    }

    Table references(Map options = [:], String column, Object targetIdentity) {
        assert rows.empty : "Declare references before adding rows to ${name}"
        assert targetIdentity != null : "Missing reference target for ${name}.${column}"
        def lower = normalized(column)
        assert !spellings.containsKey(lower) : "Duplicate or reserved column: ${name}.${column}"
        assert (options.keySet() - ['from']).isEmpty() : "Unknown reference options: ${options}"
        def source = options.getOrDefault('from', column)
        assert source instanceof String && source && !columnsBySource.containsKey(source) : "Invalid or duplicate reference source: ${source}"
        columnsBySource[source] = column
        targets[column] = targetIdentity
        spellings[lower] = column
        this
    }

    void addRow(Object key, Map foreignKeys, Map data) {
        assert key != null && !ids.containsKey(key) : "Missing or duplicate key in ${name}: ${key}"
        assert foreignKeys.keySet() == columnsBySource.keySet() && !foreignKeys.containsValue(null) :
            "Expected references ${columnsBySource.keySet()} at ${name}[${key}]"
        def values = inferredTypes == null ? encodeRow(key, data) : inferRow(data)
        ids[key] = rows.size() + 1
        rows << [key, foreignKeys.collectEntries { source, value -> [(columnsBySource[source]): value] }, values]
    }

    private Map encodeRow(Object key, Map data) {
        assert definitions.keySet().containsAll(data.keySet()) :
            "Undeclared columns at ${name}[${key}]: ${data.keySet() - definitions.keySet()}"
        definitions.collectEntries { column, definition ->
            [(column): definition.encode(data[column], "${name}[${key}].${column}")]
        }
    }

    private Map inferRow(Map data) {
        def additions = [:]
        def observed = [:]
        data.each { column, value ->
            def lower = normalized(column)
            def existing = spellings[lower] ?: additions[lower]
            assert lower != 'id' && !targets.containsKey(column) && (existing == null || existing == column) :
                "Conflicting column: ${name}.${column}"
            additions[lower] = column
            def type = affinity(value)
            observed[column] = ['TEXT', 'REAL', 'INTEGER'].find { affinity ->
                affinity == type || affinity == inferredTypes[column]
            } ?: ''
        }
        inferredTypes.putAll(observed)
        spellings.putAll(additions)
        new LinkedHashMap(data)
    }

    /** Emit this populated table once the (key, references, data) channel closes. */
    def collectRows(channel) {
        channel.reduce(this) { result, entry ->
            assert entry instanceof List && entry.size() == 3 : "Expected (key, references, data) for ${name}"
            result.addRow(entry[0], entry[1], entry[2])
            result
        }.ifEmpty { this }
    }

    int idFor(Object key) {
        assert ids.containsKey(key) : "Unknown key in ${name}: ${key}"
        ids[key]
    }

    String createStatement(Closure resolveTableName = { identity -> identity.toString() }) {
        def columns = ['id INTEGER PRIMARY KEY']
        targets.each { column, target ->
            columns << "${quote(column)} INTEGER NOT NULL REFERENCES ${quote(resolveTableName(target))}(id)"
        }
        definitions.each { column, definition -> columns << "${quote(column)} ${definition.declaration()}" }
        inferredTypes?.each { column, type -> columns << (type ? "${quote(column)} ${type}" : quote(column)) }
        uniqueKeys.each { key -> columns << "UNIQUE (${key.collect { quote(it) }.join(', ')})" }
        "CREATE TABLE ${quote(name)} (${columns.join(', ')});"
    }

    Iterable<String> jsonLines(Closure resolveRowId = null) {
        return { ->
            rows.stream().map { entry ->
                def (key, foreignKeys, data) = entry
                def fields = [id: idFor(key)] + data
                foreignKeys.each { column, targetKey ->
                    assert resolveRowId != null : "Missing row resolver for ${name}[${key}].${column}"
                    fields[column] = resolveRowId(targets[column], targetKey)
                    assert fields[column] instanceof Integer || fields[column] instanceof Long :
                        "Expected an integer ID for ${name}[${key}].${column}"
                }
                JsonOutput.toJson(fields) + '\n'
            }.iterator()
        } as Iterable
    }

    private static String normalized(Object column) {
        assert column instanceof String && column && !column.contains('\u0000') : "Invalid column: ${column}"
        column.toLowerCase(Locale.ROOT)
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
