package sql

import legacy.relation.Row
import static util.Assertions.*

class ColumnDefinition {
    final ColumnType type
    final Object expression
    final boolean nullable

    ColumnDefinition(ColumnType type, Object expression, boolean nullable) {
        this.type = type
        this.expression = expression
        this.nullable = nullable
    }

    Object resolve(Row row, String location) {
        def value = row.resolve(expression)
        assertThat(nullable || value != null, "Missing required value at ${location}")
        value == null ? null : type.encode(value, location)
    }
}
