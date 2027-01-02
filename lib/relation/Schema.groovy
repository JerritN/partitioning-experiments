package relation

import groovy.transform.PackageScope
import static util.Assertions.*

/** Independent name sets. Preserve declaration order for positional tuple imports. */
@PackageScope
final class Schema {
    final Set<String> dimensions
    final Set<String> columns

    Schema(Collection dimensions, Collection columns) {
        this.dimensions = names(dimensions, 'dimension')
        this.columns = names(columns, 'column')
    }

    private static Set<String> names(Collection input, String kind) {
        assertThat(input != null, "Expected ${kind} names")
        def result = new LinkedHashSet<String>()
        input.each { name ->
            assertIdentifier(name, "Invalid ${kind}: ${name}")
            assertThat(result.add(name), "Duplicate ${kind}: ${name}")
        }
        result.asUnmodifiable()
    }

    Schema merge(Schema other) {
        def overlap = columns.intersect(other.columns)
        assertThat(overlap.isEmpty(), "Overlapping columns: ${overlap}")
        new Schema(dimensions + other.dimensions, columns + other.columns)
    }
}
