package relation

import static util.Assertions.*

/** Immutable dimension labels. Processes pass this identity through unchanged. */
final class DimensionKey implements Serializable {
    private final Map labels

    // The no-argument constructor also allows Nextflow to restore cached keys.
    DimensionKey(Map source = [:]) {
        assertThat(source != null, 'Expected a dimension key')
        def copy = new LinkedHashMap()
        source.each { name, label ->
            assertIdentifier(name, "Invalid dimension: ${name}")
            copy[name] = Choices.normalizeLabel(label)
        }
        labels = copy.asUnmodifiable()
    }

    static DimensionKey from(Object source) {
        if (source instanceof DimensionKey) return source
        assertThat(source instanceof Map, 'Expected DimensionKey or a map')
        new DimensionKey(source)
    }

    Map asMap() { labels }
    Set getDimensions() { labels.keySet() }
    boolean contains(String name) { labels.containsKey(name) }

    Object getAt(String name) {
        assertThat(contains(name), "Unknown dimension: ${name}")
        labels[name]
    }

    DimensionKey select(Collection names) {
        def result = [:]
        names.each { name -> result[name] = this.getAt(name) }
        new DimensionKey(result)
    }

    DimensionKey drop(Collection names) {
        assertThat(dimensions.containsAll(names), "Unknown dimensions: ${names - dimensions}")
        select(dimensions - names)
    }

    DimensionKey extend(Object other) {
        def key = from(other)
        def shared = dimensions.intersect(key.dimensions)
        assertThat(shared.isEmpty(), "Duplicate dimensions: ${shared}")
        new DimensionKey(labels + key.asMap())
    }

    /** Joins may share dimensions only when both rows agree on their labels. */
    DimensionKey merge(Object other) {
        def key = from(other)
        key.asMap().each { name, label ->
            assertThat(!contains(name) || labels[name].equals(label), "Conflicting dimension: ${name}")
        }
        new DimensionKey(labels + key.asMap())
    }

    boolean equals(Object other) {
        other instanceof DimensionKey && labels.equals(other.asMap())
    }

    int hashCode() { labels.hashCode() }
    String toString() { labels.toString() }
}
