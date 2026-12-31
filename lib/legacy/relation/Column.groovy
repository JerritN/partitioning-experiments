package legacy.relation

import groovy.transform.Immutable
import static util.Assertions.*

/** A path in the value tree. Brackets also work for names reserved by Groovy. */
@Immutable
class Column {
    List<String> segments = []

    Column propertyMissing(String name) { getAt(name) }

    Column getAt(String name) {
        assertNonBlank(name, 'Empty column name')
        new Column(segments + name)
    }

    Assignment from(Object source) { new Assignment(this, source) }

    String toString() { segments.join('.') }

    boolean contains(Column other) { other.segments.take(segments.size()) == segments }

    Object read(Map values) {
        def value = values
        for (name in segments) {
            assertThat(value instanceof Map && value.containsKey(name), "Unknown column: ${this}")
            value = value[name]
        }
        value
    }

    /** Copy only branches on the path. A null value still occupies its column. */
    Map put(Map values, Object value) {
        change(values, 0, value, false)
    }

    Map remove(Map values) {
        read(values)
        change(values, 0, null, true)
    }

    private Map change(Map values, int index, Object value, boolean remove) {
        def result = new LinkedHashMap(values)
        def name = segments[index]
        if (index + 1 < segments.size()) {
            def child = values.getOrDefault(name, [:])
            assertThat(child instanceof Map, "Cannot descend into ${this} through ${name}")
            value = change(child, index + 1, value, remove)
            remove = remove && value.isEmpty()
        } else {
            assertThat(remove || !values.containsKey(name), "Duplicate column: ${this}")
        }
        if (remove) result.remove(name)
        else result[name] = value
        result
    }
}
