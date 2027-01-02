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

    Schema withColumns(Collection names) { new Schema(dimensions, names) }
    Schema withDimensions(Collection names) { new Schema(names, columns) }

    void requireColumnsPresent(Collection names) {
        if (!columns.containsAll(names)) {
            throw new IllegalArgumentException("Unknown columns: ${names - columns}")
        }
    }

    void requireDimensionsPresent(Collection names) {
        if (!dimensions.containsAll(names)) {
            throw new IllegalArgumentException("Unknown dimensions: ${names - dimensions}")
        }
    }

    void requireDimensions(Set<String> actual) {
        if (dimensions != actual) {
            throw new IllegalArgumentException("Expected identical dimensions, got ${dimensions} and ${actual}")
        }
    }

    void requireSameSchema(Schema other) {
        requireDimensions(other.dimensions)
        assertThat(columns == other.columns, "Expected identical columns, got ${columns} and ${other.columns}")
    }

    Schema merge(Schema other) {
        def overlap = columns.intersect(other.columns)
        assertThat(overlap.isEmpty(), "Overlapping columns: ${overlap}")
        new Schema(dimensions + other.dimensions, columns + other.columns)
    }
}
