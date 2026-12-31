package legacy.relation

import static util.Assertions.*

/** Dimension labels identify the row independently of its nested values. */
class Row {
    final Map key
    final Map values

    Row(Map key, Map values) {
        this.key = key.asImmutable()
        this.values = values.asImmutable()
    }

    Object propertyMissing(String name) { getAt(new Column([name])) }

    Object getAt(Column column) { column.read(values) }

    Object resolve(expression) {
        if (expression instanceof Column) return getAt(expression)
        if (expression instanceof Closure) return expression.call(this)
        if (expression instanceof List) return expression.collect { element -> resolve(element) }
        if (expression instanceof Map) return expression.collectEntries { name, field -> [(name): resolve(field)] }
        expression
    }

    Row merge(Row other) {
        new Row(key + other.key, mergeMaps(values, other.values, new Column()))
    }

    private static Map mergeMaps(Map left, Map right, Column prefix) {
        def result = new LinkedHashMap(left)
        right.each { name, value ->
            if (left.containsKey(name)) {
                assertThat(left[name] instanceof Map && value instanceof Map, "Duplicate column: ${prefix[name]}")
                result[name] = mergeMaps(left[name], value, prefix[name])
            } else {
                result[name] = value
            }
        }
        result
    }
}
