package relation

import nextflow.Channel
import static util.Assertions.*

/** Each operator creates a new schema and channel. Only process projections leave the relation. */
class Relation {
    final Set dimensions
    final Set columns
    final def rows

    private Relation(Collection dimensions, Collection columns, rows) {
        this.dimensions = dimensions.toSet().asImmutable()
        this.columns = columns.toSet().asImmutable()
        this.rows = rows
    }

    static Relation constant(Map values = [:]) {
        new Relation([], values.keySet(), Channel.of(new Row([:], values)))
    }

    /** One row per distinct label. The associated value can be a map or scalar. */
    static Relation dimension(String name, Map choices) {
        assertIdentifier(name, "Invalid dimension: ${name}")
        def entries = choices.collect { label, value -> new Row([(name): label], [(name): value]) }
        new Relation([name], [name], Channel.fromList(entries))
    }

    /** Natural inner join on shared labels, including many-to-many and Cartesian products. */
    Relation join(Relation other) {
        def shared = dimensions.intersect(other.dimensions)
        def collisions = columns.intersect(other.columns)
        assertThat(collisions.isEmpty(), "Rename or drop duplicate columns: ${collisions}")
        def left = rows.map { row -> [row.key.subMap(shared), row] }
        def right = other.rows.map { row -> [row.key.subMap(shared), row] }
        def joined = left.combine(right, by: 0).map { _key, a, b ->
            new Row(a.key + b.key, a.values + b.values)
        }
        new Relation(dimensions + other.dimensions, columns + other.columns, joined)
    }

    /** Introduce an axis after a process has produced several labelled artifacts per input. */
    Relation expand(String name, Closure labels) {
        assertIdentifier(name, "Invalid dimension: ${name}")
        assertThat(!dimensions.contains(name), "Duplicate dimension: ${name}")
        def expanded = rows.flatMap { row ->
            def choices = labels(row)
            assertThat(choices.toSet().size() == choices.size(), "Duplicate labels for ${name}")
            choices.collect { label -> new Row(row.key + [(name): label], row.values) }
        }
        new Relation(dimensions + name, columns, expanded)
    }

    Relation where(Closure predicate) {
        new Relation(dimensions, columns, rows.filter(predicate))
    }

    /** Keep matching assignments and remove the fixed axes from subsequent joins. */
    Relation fix(Map labels) {
        assertThat(dimensions.containsAll(labels.keySet()), "Unknown dimensions: ${labels.keySet() - dimensions}")
        def remaining = dimensions - labels.keySet()
        def filtered = rows.filter { row -> row.key.subMap(labels.keySet()) == labels }
        new Relation(remaining, columns, filtered.map { row -> new Row(row.key.subMap(remaining), row.values) })
    }

    Relation select(String... names) {
        def keep = names.toList()
        checkColumns(keep)
        new Relation(dimensions, keep, rows.map { row -> new Row(row.key, row.values.subMap(keep)) })
    }

    Relation drop(String... names) {
        checkColumns(names.toList())
        select(*(columns - names.toList()).toList())
    }

    Relation rename(Map replacements) {
        checkColumns(replacements.keySet())
        def names = columns.collect { column -> replacements.getOrDefault(column, column) }
        assertThat(names.toSet().size() == columns.size(), "Duplicate columns after rename: ${names}")
        new Relation(dimensions, names, rows.map { row ->
            new Row(row.key, row.values.collectEntries { column, value ->
                [(replacements.getOrDefault(column, column)): value]
            })
        })
    }

    Relation withColumn(String name, Closure calculate) {
        assertThat(!columns.contains(name), "Duplicate column: ${name}")
        new Relation(dimensions, columns + name, rows.map { row ->
            new Row(row.key, row.values + [(name): calculate(row)])
        })
    }

    /** Project into a standard Nextflow (key, ...) process input. */
    def tuples(String... names) {
        checkColumns(names.toList())
        rows.map { row -> [row.key] + names.collect { name -> row[name] } }
    }

    /** Every emitted (key, value) must correspond to exactly one input row. */
    Relation extend(Map outputs) {
        def collisions = columns.intersect(outputs.keySet())
        assertThat(collisions.isEmpty(), "Duplicate output columns: ${collisions}")
        def stream = rows.map { row -> [row.key, row] }
        outputs.each { column, output ->
            def values = output.map { item ->
                assertThat(item instanceof List && item.size() == 2, "Expected (key, value) for ${column}")
                item
            }
            stream = stream.join(values, failOnDuplicate: true, failOnMismatch: true)
                .map { key, row, value -> [key, new Row(key, row.values + [(column): value])] }
        }
        new Relation(dimensions, columns + outputs.keySet(), stream.map { _key, row -> row })
    }

    /** Collect the projected columns together, ordered by label rather than task completion. */
    Relation collectOver(String dimension) {
        assertThat(dimensions.contains(dimension), "Unknown dimension: ${dimension}")
        def remaining = dimensions - dimension
        def groups = rows.map { row -> [row.key.subMap(remaining), row] }.groupTuple()
        new Relation(remaining, columns, groups.map { key, members ->
            def ordered = members.sort(false) { a, b ->
                def x = a.key[dimension]
                def y = b.key[dimension]
                (x.class.name <=> y.class.name) ?: (x <=> y)
            }
            new Row(key, columns.collectEntries { name -> [(name): ordered.collect { row -> row[name] }] })
        })
    }

    private void checkColumns(Collection names) {
        assertThat(columns.containsAll(names), "Unknown columns: ${names - columns}")
    }
}
