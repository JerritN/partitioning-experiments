package relation

import nextflow.Channel
import static util.Assertions.*

/** A channel of rows sharing a declared set of dimensions. Keys may repeat. */
final class Relation {
    final Set<String> dimensions
    final def rows

    private Relation(Set dimensions, rows) {
        this.dimensions = dimensions
        this.rows = rows
    }

    private static Set checkedDimensions(Collection names) {
        assertThat(names != null, 'Expected dimension names')
        def result = new LinkedHashSet()
        names.each { name ->
            assertIdentifier(name, "Invalid dimension: ${name}")
            assertThat(result.add(name), "Duplicate dimension: ${name}")
        }
        result.asUnmodifiable()
    }

    private static DimensionKey checkedKey(Set dimensions, Object key) {
        def actual = DimensionKey.from(key)
        assertThat(actual.dimensions == dimensions, "Expected dimensions ${dimensions}, got ${actual}")
        actual
    }

    private static Row checkedRow(Set dimensions, Object row) {
        assertThat(row instanceof Row, 'Expected a Row')
        checkedKey(dimensions, row.key)
        row
    }

    static Relation empty(Collection dimensions = []) {
        new Relation(checkedDimensions(dimensions), Channel.empty())
    }

    /** One dimensionless row, including when its value map is empty. */
    static Relation constant(Object values = [:]) {
        new Relation(checkedDimensions([]), Channel.of(new Row([:], values)))
    }

    /** Validate inside the operator, before Nextflow can discard a null result. */
    static Relation fromChannel(Collection dimensions, channel, Closure transform = { it }) {
        def names = checkedDimensions(dimensions)
        new Relation(names, channel.map { item -> checkedRow(names, transform.call(item)) })
    }

    static Relation fromValues(channel, Closure transform = { it }) {
        fromChannel([], channel) { item -> new Row([:], transform.call(item)) }
    }

    /** Interpret each process tuple as (key, value, ...) using the supplied destinations. */
    static Relation fromTuples(Collection dimensions, channel, Column... destinations) {
        Values.checkPaths(destinations)
        def paths = destinations.toList()
        fromChannel(dimensions, channel) { item ->
            assertThat(item instanceof List && item.size() == paths.size() + 1,
                "Expected a key and ${paths.size()} tuple values")
            def values = new Values()
            paths.eachWithIndex { column, i -> values = values.insert(column, item[i + 1]) }
            new Row(item[0], values)
        }
    }

    Relation mapRows(Closure transform) { mapRows(dimensions, transform) }

    Relation mapRows(Collection names, Closure transform) {
        fromChannel(names, rows, transform)
    }

    Relation flatMapRows(Closure transform) { flatMapRows(dimensions, transform) }

    Relation flatMapRows(Collection names, Closure transform) {
        def output = checkedDimensions(names)
        new Relation(output, rows.flatMap { row ->
            def results = transform.call(row)
            assertThat(results instanceof Collection, 'Expected a collection of rows')
            results.collect { checkedRow(output, it) }
        })
    }

    Relation where(Closure predicate) {
        new Relation(dimensions, rows.filter(predicate))
    }

    /** Aggregate original rows by a derived key. Member order is unspecified. */
    Relation groupBy(Collection names, Closure grouping, Closure aggregate) {
        def output = checkedDimensions(names)
        def groups = rows.map { row -> [checkedKey(output, grouping.call(row)), row] }.groupTuple()
        new Relation(output, groups.map { key, members ->
            new Row(key, aggregate.call(key, members))
        })
    }

    private def keyed(Set shared) {
        rows.map { row -> [shared == dimensions ? row.key : row.key.select(shared), row] }
    }

    /** Natural inner join, including many-to-many matches and Cartesian products. */
    Relation join(Relation other, Closure combine = null) {
        def shared = dimensions.intersect(other.dimensions)
        def pairs = keyed(shared).combine(other.keyed(shared), by: 0)
        def merged = pairs.map { key, left, right ->
            if (combine == null) return left.merge(right)
            new Row(left.key.merge(right.key), combine.call(left, right))
        }
        new Relation((dimensions + other.dimensions).asUnmodifiable(), merged)
    }

    /** Both sources must contain exactly one row for every key in either source. */
    Relation joinExact(Relation other) {
        requireSameDimensions(other)
        def pairs = keyed(dimensions).join(other.keyed(dimensions),
            failOnDuplicate: true, failOnMismatch: true)
        new Relation(dimensions, pairs.map { key, left, right -> left.merge(right) })
    }

    /** Interleave all rows without deduplication. */
    Relation mix(Relation... others) {
        others.each { requireSameDimensions(it) }
        if (!others) return this
        new Relation(dimensions, rows.mix(*others.collect { it.rows }))
    }

    private void requireSameDimensions(Relation other) {
        assertThat(dimensions == other.dimensions,
            "Expected identical dimensions, got ${dimensions} and ${other.dimensions}")
    }

    def extract(Object expression) {
        rows.map { row ->
            def value = row.resolve(expression)
            assertThat(value != null, "Null extraction for key ${row.key}")
            value
        }
    }

    def tuples(Object... expressions) {
        rows.map { row -> [row.key] + expressions.collect { row.resolve(it) } }
    }
}
