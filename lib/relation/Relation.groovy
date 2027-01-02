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
            schema.requireDimensions(key.dimensions)
            def fields = [:]
            schema.columns.eachWithIndex { name, i -> fields[name] = item[i + 1] }
            new Row(key, fields)
        })
    }

    /** Reuse only the dimension names. The output stream determines all rows. */
    Relation resultsFrom(channel, String... columns) {
        fromKeyedTuples(dimensions, channel, columns)
    }

    // Capture the complete source-to-destination mapping before rows arrive.
    private static Map projection(Collection names, Map renames = [:]) {
        names.collectEntries { name -> [(name): renames.getOrDefault(name, name)] }
    }

    Relation select(String... names) {
        def requested = names.toList()
        schema.requireColumnsPresent(requested)
        def result = schema.withColumns(requested)
        def mapping = projection(result.columns)
        new Relation(result, rows.map { row -> row.projectColumns(mapping) })
    }

    Relation remove(String... names) {
        def removed = names.toList()
        schema.requireColumnsPresent(removed)
        select(*(columns - removed).toList())
    }

    Relation rename(Map renames) {
        schema.requireColumnsPresent(renames.keySet())
        def mapping = projection(columns, renames)
        def result = schema.withColumns(mapping.values())
        new Relation(result, rows.map { row -> row.projectColumns(mapping) })
    }

    Relation removeDimensions(String... names) {
        def removed = names.toList()
        schema.requireDimensionsPresent(removed)
        def result = schema.withDimensions(dimensions - removed)
        def mapping = projection(result.dimensions)
        new Relation(result, rows.map { row -> row.projectDimensions(mapping) })
    }

    Relation renameDimensions(Map renames) {
        schema.requireDimensionsPresent(renames.keySet())
        def mapping = projection(dimensions, renames)
        def result = schema.withDimensions(mapping.values())
        new Relation(result, rows.map { row -> row.projectDimensions(mapping) })
    }

    private static Object evaluate(Object value, Row row) {
        value instanceof Closure ? value.call(row) : value
    }

    Relation extend(String name, Object value) {
        def result = schema.withColumns(columns.toList() + [name])
        new Relation(result, rows.map { row -> row.withColumn(name, evaluate(value, row)) })
    }

    Relation replace(String name, Object value) {
        schema.requireColumnsPresent([name])
        new Relation(schema, rows.map { row -> row.withColumn(name, evaluate(value, row)) })
    }

    Relation extendDimension(String name, Object label) {
        def result = schema.withDimensions(dimensions.toList() + [name])
        new Relation(result, rows.map { row ->
            row.withKey(row.key.extend([(name): evaluate(label, row)]))
        })
    }

    Relation where(Closure predicate) {
        new Relation(schema, rows.filter(predicate))
    }

    private def keyed(Set shared) {
        def complete = shared == dimensions
        rows.map { row -> [complete ? row.key : row.key.select(shared), row] }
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
        schema.requireDimensions(other.dimensions)
        def result = schema.merge(other.schema)
        def pairs = keyed(dimensions).join(other.keyed(dimensions),
            failOnDuplicate: true, failOnMismatch: true)
        new Relation(result, pairs.map { key, left, right -> left.merge(right) })
    }

    /** Interleave all rows without deduplication. */
    Relation mix(Relation... others) {
        others.each { other -> schema.requireSameSchema(other.schema) }
        if (!others) return this
        new Relation(schema, rows.mix(*others.collect { it.rows }))
    }

    def toChannel(Closure projection) {
        rows.map { row ->
            def value = projection.call(row)
            // Nextflow's map would silently discard a null emission.
            if (value == null) {
                throw new IllegalArgumentException("Null extraction for key ${row.key}")
            }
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
