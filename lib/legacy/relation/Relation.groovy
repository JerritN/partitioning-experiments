package legacy.relation

import nextflow.Channel
import static util.Assertions.*

/** Operators preserve the input relation. Dimensions determine joins independently of the payload. */
class Relation {
    final Set dimensions
    final def rows

    private Relation(Collection dimensions, rows) {
        this.dimensions = dimensions.toSet().asImmutable()
        this.rows = rows
    }

    static Relation constant(Map values = [:]) {
        new Relation([], Channel.of(new Row([:], values)))
    }

    /** One row per distinct label. The associated value can be a map or scalar. */
    static Relation dimension(String name, Map choices) {
        assertIdentifier(name, "Invalid dimension: ${name}")
        def entries = choices.collect { label, value -> new Row([(name): label], [(name): value]) }
        new Relation([name], Channel.fromList(entries))
    }

    /** Natural inner join on shared labels, including many-to-many and Cartesian products. */
    Relation join(Relation other) {
        def shared = dimensions.intersect(other.dimensions)
        def left = rows.map { row -> [row.key.subMap(shared), row] }
        def right = other.rows.map { row -> [row.key.subMap(shared), row] }
        def joined = left.combine(right, by: 0).map { _key, a, b ->
            a.merge(b)
        }
        new Relation(dimensions + other.dimensions, joined)
    }

    Relation expand(String name, Collection labels) { expand(name) { row -> labels } }

    /** Introduce an axis after a process has produced several labelled artifacts per input. */
    Relation expand(String name, Closure labels) {
        assertIdentifier(name, "Invalid dimension: ${name}")
        assertThat(!dimensions.contains(name), "Duplicate dimension: ${name}")
        def expanded = rows.flatMap { row ->
            def choices = labels(row)
            assertThat(choices.toSet().size() == choices.size(), "Duplicate labels for ${name}")
            choices.collect { label -> new Row(row.key + [(name): label], row.values) }
        }
        new Relation(dimensions + name, expanded)
    }

    Relation where(Closure predicate) {
        new Relation(dimensions, rows.filter(predicate))
    }

    /** Keep matching assignments and remove the fixed axes from subsequent joins. */
    Relation fix(Map labels) {
        assertThat(dimensions.containsAll(labels.keySet()), "Unknown dimensions: ${labels.keySet() - dimensions}")
        def remaining = dimensions - labels.keySet()
        def filtered = rows.filter { row -> row.key.subMap(labels.keySet()) == labels }
        new Relation(remaining, filtered.map { row -> new Row(row.key.subMap(remaining), row.values) })
    }

    /** Resolve all sources against the original row, including simultaneous renames. */
    Relation project(Object... fields) { transform(fields, false, false) }

    Relation select(Column... columns) { project(*columns) }

    Relation extend(Object... fields) { transform(fields, true, false) }

    Relation rename(Assignment... fields) { transform(fields, true, true) }

    private Relation transform(Object[] fields, boolean retain, boolean move) {
        def assignments = assignmentsFor(fields)
        if (move) {
            assertThat(assignments.every { field -> field.source instanceof Column }, 'Rename requires column sources')
            checkPaths(assignments*.source)
        }
        new Relation(dimensions, rows.map { row ->
            def values = retain ? row.values : [:]
            if (move) {
                assignments.each { field -> values = field.source.remove(values) }
            }
            assignments.each { field ->
                values = field.destination.put(values, row.resolve(field.source))
            }
            new Row(row.key, values)
        })
    }

    Relation drop(Column... columns) {
        checkPaths(columns.toList())
        new Relation(dimensions, rows.map { row ->
            def values = row.values
            columns.each { column -> values = column.remove(values) }
            new Row(row.key, values)
        })
    }

    /** Project into a standard Nextflow (key, ...) process input. */
    def tuples(Object... fields) {
        rows.map { row -> [row.key] + fields.collect { field -> row.resolve(field) } }
    }

    /** Every emitted (key, value) must correspond to exactly one input row. */
    Relation attach(Assignment... outputs) {
        checkPaths(outputs*.destination)
        def stream = rows.map { row -> [row.key, row] }
        outputs.each { output ->
            def column = output.destination
            def values = output.source.map { item ->
                assertThat(item instanceof List && item.size() == 2, "Expected (key, value) for ${column}")
                item
            }
            stream = stream.join(values, failOnDuplicate: true, failOnMismatch: true)
                .map { key, row, value -> [key, new Row(key, column.put(row.values, value))] }
        }
        new Relation(dimensions, stream.map { _key, row -> row })
    }

    /** Collect whole namespaces by default, or just the requested paths. */
    Relation collectOver(String dimension, Column... columns) {
        assertThat(dimensions.contains(dimension), "Unknown dimension: ${dimension}")
        checkPaths(columns.toList())
        def remaining = dimensions - dimension
        def groups = rows.map { row -> [row.key.subMap(remaining), row] }.groupTuple()
        new Relation(remaining, groups.map { key, members ->
            def ordered = members.sort(false) { a, b ->
                def x = a.key[dimension]
                def y = b.key[dimension]
                (x.class.name <=> y.class.name) ?: (x <=> y)
            }
            def paths = columns ?: ordered.first().values.keySet().collect { name -> new Column([name]) }
            def values = [:]
            paths.each { column ->
                values = column.put(values, ordered.collect { row -> row[column] })
            }
            new Row(key, values)
        })
    }

    private static List assignmentsFor(Object[] fields) {
        def assignments = fields.collectMany { field ->
            if (field instanceof Map) {
                return field.collect { name, value -> new Column([name]).from(value) }
            }
            if (field instanceof Column) return [field.from(field)]
            assertThat(field instanceof Assignment, "Expected a column, assignment or map, got ${field}")
            [field]
        }
        checkPaths(assignments*.destination)
        assignments
    }

    private static void checkPaths(List paths) {
        paths.eachWithIndex { column, index ->
            assertThat(!column.segments.isEmpty(), 'Expected a non-empty column path')
            paths.take(index).each { previous ->
                assertThat(!previous.contains(column) && !column.contains(previous),
                    "Overlapping columns: ${previous} and ${column}")
            }
        }
    }
}
