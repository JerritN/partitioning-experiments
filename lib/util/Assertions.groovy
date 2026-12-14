package util

class Assertions {
    static void assertThat(boolean condition, String message) {
        if (!condition) throw new IllegalArgumentException(message)
    }

    static void assertNonBlank(Object value, String message) {
        assertThat(value instanceof String && !value.trim().isEmpty(), message)
    }

    static void assertIdentifier(Object value, String message) {
        assertThat(value instanceof String && value ==~ /[A-Za-z_][A-Za-z0-9_]*/, message)
    }

    static void assertOnlyKeys(Object value, Collection allowedKeys, String location) {
        assertThat(value instanceof Map, "Expected a map at ${location}")
        def unknown = value.keySet() - allowedKeys
        assertThat(unknown.empty, "Unknown keys at ${location}: ${unknown}")
    }
}
