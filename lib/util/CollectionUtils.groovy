package util

class CollectionUtils {

    /**
     * Converts a single value or collection into a list.
     * Returns an empty list for null.
     */
    static List asList(Object value) {
        if (value == null) return []
        if (value instanceof Collection) return value.toList()
        return [value]
    }

    /**
     * Finds a file with the given name in a collection of files.
     * Throws an exception if no match is found.
     */
    static Object findFile(Object files, String name) {
        def match = asList(files).find { file -> file.name == name }
        assert match != null : "File not found: ${name}"
        return match
    }

    /** Visit map values and list elements, including null leaves. */
    static void eachLeaf(Object value, Closure visit) {
        if (value instanceof Map) {
            value.values().each { eachLeaf(it, visit) }
        } else if (value instanceof List) {
            value.each { eachLeaf(it, visit) }
        } else {
            visit.call(value)
        }
    }

    /** Transform each original leaf once. Returned collections are data, not expressions. */
    static Object mapLeaves(Object value, Closure transform) {
        if (value instanceof Map) {
            return value.collectEntries { key, child -> [(key): mapLeaves(child, transform)] }
        }
        if (value instanceof List) {
            return value.collect { mapLeaves(it, transform) }
        }
        transform.call(value)
    }
}
