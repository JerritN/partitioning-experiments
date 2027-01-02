package relation

import groovy.transform.PackageScope
import static util.Assertions.*

/** A dimension key and named payloads. Nested objects belong to the caller. */
final class Row {
    final DimensionKey key
    private final Map<String, Object> fields

    /** Takes ownership of the field map. Callers must never modify it afterwards. */
    @PackageScope
    Row(DimensionKey key, Map fields) {
        this.key = key
        this.fields = fields.asUnmodifiable()
    }

    Object getAt(String column) {
        assertThat(fields.containsKey(column), "Unknown column: ${column}")
        fields.get(column)
    }

    /** Schema.merge has already established that the columns are disjoint. */
    @PackageScope
    Row merge(Row other) {
        new Row(key.merge(other.key), fields + other.fields)
    }
}
