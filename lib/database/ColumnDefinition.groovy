package database

import groovy.json.JsonOutput

/** A declared scalar column and its conversion to a SQLite storage value. */
class ColumnDefinition {
    final ColumnType type
    final boolean nullable

    ColumnDefinition(ColumnType type, Map options) {
        assert (options.keySet() - ['nullable']).isEmpty() : "Unknown column options: ${options}"
        def optional = options.getOrDefault('nullable', false)
        assert optional instanceof Boolean : "Expected a boolean nullable option"
        this.type = type
        this.nullable = optional
    }

    String declaration() {
        type.storage + (nullable ? '' : ' NOT NULL')
    }

    Object encode(Object value, String location) {
        if (value == null) {
            assert nullable : "Missing required value at ${location}"
            return null
        }
        switch (type) {
            case ColumnType.INTEGER:
                if (value instanceof Byte || value instanceof Short || value instanceof Integer ||
                    value instanceof Long || (value instanceof BigInteger && value.bitLength() <= 63)) {
                    return value.longValue()
                }
                break
            case ColumnType.REAL:
                if (value instanceof Number && Double.isFinite(value.doubleValue())) return value.doubleValue()
                break
            case ColumnType.TEXT:
                if (value instanceof CharSequence) return value.toString()
                break
            case ColumnType.BOOLEAN:
                if (value instanceof Boolean) return value ? 1 : 0
                break
            case ColumnType.JSON:
                if (value instanceof Map || value instanceof List) return JsonOutput.toJson(value)
                break
        }
        throw new IllegalArgumentException("Expected ${type} at ${location}, got ${value.getClass().simpleName}")
    }
}
