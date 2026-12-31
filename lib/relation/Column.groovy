package relation

import groovy.transform.EqualsAndHashCode
import static util.Assertions.*

/** Immutable path. Use brackets for fields such as col['segments']. */
@EqualsAndHashCode
final class Column {
    final List<String> segments

    Column(List<String> segments = []) {
        segments.each { assertNonBlank(it, 'Empty column name') }
        this.segments = segments.asImmutable()
    }

    Column propertyMissing(String name) { getAt(name) }

    Column getAt(String name) { new Column(segments + [name]) }

    /** A column contains itself and all its descendants. */
    boolean contains(Column other) { other.segments.take(segments.size()) == segments }

    String toString() { segments.join('.') }
}
