package experiment

import java.nio.file.Path
import relation.Relation
import static util.Assertions.*

class ExperimentParameters {
    final String name
    final Map dimensions
    private final Map groups

    static ExperimentParameters read(Path path) {
        new ExperimentParameters(ExperimentFile.read(path))
    }

    ExperimentParameters(Map document) {
        assertOnlyKeys(document, ['name', 'dimensions', 'parameters', 'stages'], 'experiment parameters')
        assertNonBlank(document.name, 'Expected an experiment name')
        name = document.name
        dimensions = checkedMap(document.getOrDefault('dimensions', [:]), 'dimensions').collectEntries { id, choices ->
            assertIdentifier(id, "Invalid dimension: ${id}")
            [(id): normalizeChoices(id, choices)]
        }
        assertThat(!(document.containsKey('parameters') && document.containsKey('stages')),
            "Use either parameters or the legacy stages key")
        groups = checkedMap(document.getOrDefault('parameters', document.getOrDefault('stages', [:])), 'parameters')
    }

    Relation dimension(String id) {
        assertThat(dimensions.containsKey(id), "Unknown dimension: ${id}")
        Relation.dimension(id, dimensions[id])
    }

    /** Expand only the references remaining in this group after merging its defaults and overrides. */
    Relation parameters(Map options = [:], String id) {
        assertOnlyKeys(options, ['defaults', 'overrides'], id)
        assertThat(groups.containsKey(id) || options, "Missing parameter group: ${id}")
        def supplied = checkedMap(groups.getOrDefault(id, [:]), id)
        def merged = merge(merge(options.getOrDefault('defaults', [:]), supplied), options.getOrDefault('overrides', [:]))
        def names = new LinkedHashSet()
        def template = transform(merged) { value ->
            def parsed = parseReference(value)
            if (parsed instanceof DimensionReference) names.add(parsed.dimension)
            parsed
        }
        def relation = Relation.constant()
        names.each { name -> relation = relation.join(dimension(name).select()) }
        relation.withColumn("${id}.params") { row ->
            transform(template) { value ->
                value instanceof DimensionReference ? value.resolve(dimensions, row.key, id) : value
            }
        }
    }

    private static Object transform(value, Closure leaf) {
        if (value instanceof List) return value.collect { element -> transform(element, leaf) }
        if (value instanceof Map) return value.collectEntries { name, field -> [(name): transform(field, leaf)] }
        leaf(value)
    }

    private static Map normalizeChoices(String name, choices) {
        def labels = choices instanceof Map ? choices.keySet() : choices
        assertThat((choices instanceof Map || choices instanceof List) && !labels.isEmpty(),
            "Expected named choices or a nonempty list of labels for ${name}")
        labels.each { label ->
            if (!(label instanceof Number || label instanceof Boolean)) {
                assertNonBlank(label, "Invalid choice label in ${name}: ${label}")
            }
        }
        if (choices instanceof Map) return choices
        assertThat(labels.toSet().size() == labels.size(), "Duplicate choices in ${name}")
        labels.collectEntries { label -> [(label): label] }
    }

    DimensionReference ref(String dimension, String... fields) {
        new DimensionReference(dimension, fields.toList())
    }

    private static Map merge(Map base, Map changes) {
        def result = new LinkedHashMap(base)
        changes.each { key, value ->
            result[key] = value instanceof Map && base[key] instanceof Map ? merge(base[key], value) : value
        }
        result
    }

    private static Map checkedMap(value, String location) {
        assertThat(value instanceof Map, "Expected a map at ${location}")
        value
    }

    private static Object parseReference(value) {
        if (!(value instanceof String) || !value.contains('${')) return value

        def match = value =~ /^\$\{([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*)\}$/
        assertThat(match.matches(), "Expected a whole-value dimension reference: ${value}")
        def path = match.group(1).tokenize('.')

        return new DimensionReference(path.first(), path.tail())
    }
}
