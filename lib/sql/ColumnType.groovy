package sql

import groovy.json.JsonOutput

enum ColumnType {
    INTEGER('INTEGER'), REAL('REAL'), TEXT('TEXT'), BOOLEAN('INTEGER'), JSON('TEXT')

    final String storageType

    ColumnType(String storageType) { this.storageType = storageType }

    /** Convert a non-null relation value to its SQLite scalar representation. */
    Object encode(Object value, String location) {
        switch (this) {
            case INTEGER:
                if (value instanceof Byte || value instanceof Short || value instanceof Integer ||
                    value instanceof Long || (value instanceof BigInteger && value.bitLength() <= 63)) {
                    return value.longValue()
                }
                break
            case REAL:
                if (value instanceof Number && Double.isFinite(value.doubleValue())) return value.doubleValue()
                break
            case TEXT:
                if (value instanceof CharSequence) return value.toString()
                break
            case BOOLEAN:
                if (value instanceof Boolean) return value ? 1 : 0
                break
            case JSON:
                if (value instanceof Map || value instanceof List) return JsonOutput.toJson(value)
                break
        }
        throw new IllegalArgumentException("Expected ${this} at ${location}, got ${value.getClass().simpleName}")
    }
}
