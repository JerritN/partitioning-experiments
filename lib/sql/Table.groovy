package sql

import legacy.relation.Relation
import static util.Assertions.*

/** A source relation and its SQL projection. Rows stay in the relation. */
class Table {
    final String name
    final Relation source
    private final Map<String, ColumnDefinition> fields = [:]
    private final Map<String, ReferenceDefinition> links = [:]
    private final List<List<String>> constraints = []

    Table(String name, Relation source) {
        this.name = name
        this.source = source
    }

    Map getColumns() { Collections.unmodifiableMap(fields) }
    Map getReferences() { Collections.unmodifiableMap(links) }
    List getUniqueConstraints() { Collections.unmodifiableList(constraints) }

    Table integer(Map options = [:], String column, Object expression) {
        addColumn(ColumnType.INTEGER, options, column, expression)
    }

    Table real(Map options = [:], String column, Object expression) {
        addColumn(ColumnType.REAL, options, column, expression)
    }

    Table text(Map options = [:], String column, Object expression) {
        addColumn(ColumnType.TEXT, options, column, expression)
    }

    Table 'boolean'(Map options = [:], String column, Object expression) {
        addColumn(ColumnType.BOOLEAN, options, column, expression)
    }

    Table json(Map options = [:], String column, Object expression) {
        addColumn(ColumnType.JSON, options, column, expression)
    }

    private Table addColumn(ColumnType type, Map options, String column, Object expression) {
        checkName(column)
        assertOnlyKeys(options, ['nullable'], "${name}.${column}")
        def nullable = options.getOrDefault('nullable', false)
        assertThat(nullable instanceof Boolean, "Invalid nullable option at ${name}.${column}")
        fields[column] = new ColumnDefinition(type, expression, nullable)
        this
    }

    /** Infer a parent key only when all its dimensions survive in this relation. */
    Table references(String column, Table parent) {
        assertThat(parent != null, "Missing target for ${name}.${column}")
        def dimensions = parent.source.dimensions
        assertThat(source.dimensions.containsAll(dimensions),
            "Explicit key required for ${name}.${column}, missing dimensions ${dimensions - source.dimensions}")
        references(column, parent, { row -> row.key.subMap(dimensions) })
    }

    Table references(String column, Table parent, Object expression) {
        checkName(column)
        assertThat(parent != null, "Missing target for ${name}.${column}")
        assertThat(expression != null, "Missing key expression for ${name}.${column}")
        links[column] = new ReferenceDefinition(parent, expression)
        this
    }

    Table unique(String... columns) {
        def names = columns.toList()
        assertThat(!names.isEmpty() && names.toSet().size() == names.size(), "Invalid unique constraint on ${name}: ${names}")
        names.each { column ->
            assertThat(fields.containsKey(column) || links.containsKey(column), "Unknown column: ${name}.${column}")
        }
        assertThat(!constraints.any { it.toSet() == names.toSet() }, "Duplicate unique constraint on ${name}: ${names}")
        constraints.add(names.asImmutable())
        this
    }

    /** Pass these expressions to Relation.tuples to evaluate only as rows arrive. */
    Map getColumnExpressions() { expressions(fields) }
    Map getReferenceExpressions() { expressions(links) }

    private Map expressions(Map definitions) {
        definitions.collectEntries { column, definition ->
            [(column): { row -> definition.resolve(row, "${name}.${column}") }]
        }
    }

    private void checkName(String column) {
        assertIdentifier(column, "Invalid column name: ${column}")
        def names = ['id', 'dimension_choices'] + fields.keySet() + links.keySet()
        assertThat(!names.any { it.equalsIgnoreCase(column) }, "Duplicate or reserved column: ${name}.${column}")
    }
}
