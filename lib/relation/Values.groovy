package relation

import util.CollectionUtils
import static util.Assertions.*

/** Immutable map/list structure. Other objects, including files and expressions, are opaque leaves. */
final class Values {
    private final Map data
    private static final Object MISSING = new Object()

    Values(Map source = [:]) {
        this(source, false)
    }

    /** Internal updates already froze new branches and can share unchanged ones. */
    private Values(Map source, boolean frozen) {
        assertThat(source != null, 'Expected a map of values')
        data = frozen ? source : freeze(source)
    }

    static Values from(Object source) {
        if (source instanceof Values) return source
        assertThat(source instanceof Map, 'Expected Values or a map')
        new Values(source)
    }

    @groovy.transform.PackageScope
    static Object freeze(Object value) {
        if (value instanceof Values) return value.asMap()
        if (value instanceof Map) {
            return value.collectEntries { key, child -> [(key): freeze(child)] }.asUnmodifiable()
        }
        if (value instanceof List) return value.collect { freeze(it) }.asUnmodifiable()
        value
    }

    Map asMap() { data }

    boolean contains(Column column) { !lookup(column).is(MISSING) }

    Object getAt(Column column) {
        def value = lookup(column)
        assertThat(!value.is(MISSING), "Unknown column: ${column}")
        value
    }

    private Object lookup(Column column) {
        def value = data
        for (name in column.segments) {
            if (!(value instanceof Map) || !value.containsKey(name)) return MISSING
            value = value[name]
        }
        value
    }

    Values insert(Column column, Object value) {
        checkPath(column)
        new Values(change(data, column, 0, freeze(value), false), true)
    }

    Values drop(Column... columns) {
        Map result = data
        checkPaths(columns)
        columns.each { column ->
            assertThat(contains(column), "Unknown column: ${column}")
            result = change(result, column, 0, null, true)
        }
        new Values(result, true)
    }

    @groovy.transform.PackageScope
    static void checkPaths(Column[] columns) {
        columns.eachWithIndex { column, index ->
            checkPath(column)
            columns.take(index).each { previous ->
                assertThat(!previous.contains(column) && !column.contains(previous),
                    "Overlapping columns: ${previous} and ${column}")
            }
        }
    }

    private static void checkPath(Column column) {
        assertThat(column != null && !column.segments.isEmpty(), 'Expected a non-empty column path')
    }

    /** Copy only the affected path and prune empty ancestors on removal. */
    private static Map change(Map source, Column column, int index, Object value, boolean remove) {
        def result = new LinkedHashMap(source)
        def name = column.segments[index]
        if (index + 1 < column.segments.size()) {
            def child = source.getOrDefault(name, [:])
            assertThat(child instanceof Map, "Cannot descend into ${column} through ${name}")
            value = change(child, column, index + 1, value, remove)
            remove = remove && value.isEmpty()
        } else {
            assertThat(remove || !source.containsKey(name), "Duplicate column: ${column}")
        }
        if (remove) result.remove(name)
        else result[name] = value
        result.asUnmodifiable()
    }

    Values extend(Object other) { combine(from(other), true) }

    Values defaults(Object other) { from(other).combine(this, false) }

    Values overwrite(Object other) { combine(from(other), false) }

    private Values combine(Values other, boolean strict) {
        new Values(merge(data, other.asMap(), strict, ''), true)
    }

    /** Merge maps recursively. Lists and explicit nulls occupy a complete column. */
    private static Map merge(Map left, Map right, boolean strict, String prefix) {
        def result = new LinkedHashMap(left)
        right.each { name, value ->
            if (left.containsKey(name)) {
                if (left[name] instanceof Map && value instanceof Map) {
                    value = merge(left[name], value, strict, "${prefix}${name}.")
                } else if (strict) {
                    throw new IllegalArgumentException("Duplicate column: ${prefix}${name}")
                }
            }
            result[name] = value
        }
        result.asUnmodifiable()
    }

    Values mapLeaves(Closure transform) {
        new Values(CollectionUtils.mapLeaves(data, transform))
    }

    void eachLeaf(Closure visit) {
        CollectionUtils.eachLeaf(data, visit)
    }
}
