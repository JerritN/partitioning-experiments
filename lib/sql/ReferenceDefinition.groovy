package sql

import legacy.relation.Row
import static util.Assertions.*

class ReferenceDefinition {
    final Table target
    final Object expression

    ReferenceDefinition(Table target, Object expression) {
        this.target = target
        this.expression = expression
    }

    /** Resolve the parent's dimension labels. Row IDs are assigned separately. */
    Map resolve(Row row, String location) {
        def key = row.resolve(expression)
        def dimensions = target.source.dimensions
        assertThat(key instanceof Map && key.keySet() == dimensions,
            "Expected key for ${target.name} with dimensions ${dimensions} at ${location}, got ${key}")
        key.asImmutable()
    }
}
