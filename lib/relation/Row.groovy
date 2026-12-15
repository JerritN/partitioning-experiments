package relation

import static util.Assertions.*

/** Dimension labels identify the row. Qualified column names are literal strings. */
class Row {
    final Map key
    final Map values

    Row(Map key, Map values) {
        this.key = key.asImmutable()
        this.values = values.asImmutable()
    }

    Object getAt(String column) {
        assertThat(values.containsKey(column), "Unknown column '${column}', available: ${values.keySet()}")
        values[column]
    }
}
