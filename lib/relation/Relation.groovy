package relation

import nextflow.Channel
import static util.Assertions.*

/** A channel of rows with a fixed schema. Keys and complete rows may repeat. */
final class Relation {
    private final Schema schema
    private final def rows

    private Relation(Schema schema, rows) {
        this.schema = schema
        this.rows = rows
    }

    Set<String> getDimensions() { schema.dimensions }
    Set<String> getColumns() { schema.columns }

    /** One row with an empty key and no columns. */
    static Relation unit() {
        new Relation(new Schema([], []), Channel.of(new Row(new DimensionKey(), [:])))
    }

    static Relation empty(Collection dimensions, Collection columns) {
        new Relation(new Schema(dimensions, columns), Channel.empty())
    }

    /** Keep each emission intact, including lists and maps. */
    static Relation fromChannel(channel, String column) {
        def schema = new Schema([], [column])
        def key = new DimensionKey()
        new Relation(schema, channel.map { item -> new Row(key, [(column): item]) })
    }

    static Relation fromKeyedTuples(Collection dimensions, channel, String... columns) {
        def schema = new Schema(dimensions, columns.toList())
        new Relation(schema, channel.map { item ->
            assertThat(item instanceof List && item.size() == schema.columns.size() + 1,
                "Expected a tuple of length ${schema.columns.size() + 1} with key and columns ${schema.columns}")
            def key = item[0]
            assertThat(key instanceof DimensionKey, 'Expected a DimensionKey as the first tuple item')
            assertThat(key.dimensions == schema.dimensions,
                "Expected dimensions ${schema.dimensions}, got ${key.dimensions}")
            def fields = [:]
            schema.columns.eachWithIndex { name, i -> fields[name] = item[i + 1] }
            new Row(key, fields)
        })
    }

    /** Reuse only the dimension names. The output stream determines all rows. */
    Relation resultsFrom(channel, String... columns) {
        fromKeyedTuples(dimensions, channel, columns)
    }

    Relation where(Closure predicate) {
        new Relation(schema, rows.filter(predicate))
    }

    private def keyed(Set shared) {
        rows.map { row -> [shared == dimensions ? row.key : row.key.select(shared), row] }
    }

    /** Natural inner join, including many-to-many matches and Cartesian products. */
    Relation join(Relation other) {
        def result = schema.merge(other.schema)
        def shared = dimensions.intersect(other.dimensions)
        def pairs = keyed(shared).combine(other.keyed(shared), by: 0)
        new Relation(result, pairs.map { key, left, right -> left.merge(right) })
    }

    /** Both sources must contain exactly one row for every key in either source. */
    Relation joinExact(Relation other) {
        requireSameDimensions(other)
        def result = schema.merge(other.schema)
        def pairs = keyed(dimensions).join(other.keyed(dimensions),
            failOnDuplicate: true, failOnMismatch: true)
        new Relation(result, pairs.map { key, left, right -> left.merge(right) })
    }

    /** Interleave all rows without deduplication. */
    Relation mix(Relation... others) {
        others.each { other ->
            requireSameDimensions(other)
            assertThat(columns == other.columns, "Expected identical columns, got ${columns} and ${other.columns}")
        }
        if (!others) return this
        new Relation(schema, rows.mix(*others.collect { it.rows }))
    }

    private void requireSameDimensions(Relation other) {
        assertThat(dimensions == other.dimensions,
            "Expected identical dimensions, got ${dimensions} and ${other.dimensions}")
    }

    def toChannel(Closure projection) {
        rows.map { row ->
            def value = projection.call(row)
            // Nextflow's map would silently discard a null emission.
            assertThat(value != null, "Null extraction for key ${row.key}")
            value
        }
    }

    def toKeyedTuples(Closure projection) {
        toChannel { row ->
            def fields = projection.call(row)
            assertThat(fields instanceof List, 'Expected a list of tuple values')
            [row.key] + fields
        }
    }
}
