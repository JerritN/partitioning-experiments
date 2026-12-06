package experiment.dag

import experiment.DimensionReference
import groovy.transform.TupleConstructor
import static util.Assertions.*

@TupleConstructor
class DagCompiler {
    final Map dimensions
    final Map templates
    final Map bindings
    final List selections

    Map<String, StagePlan> compile() {
        Map<String, StagePlan> plans = [:]
        def pending = templates.keySet().toList()
        while (pending) {
            def id = pending.find { plans.keySet().containsAll(bindings[it].values()) }
            assertThat(id != null, "Cyclic stage dependencies among ${pending}")
            plans[id] = compileStage(id, plans)
            pending.removeElement(id)
        }
        def unused = dimensions.keySet() - plans.values().collectMany { it.dimensionNames }.toSet()
        assertThat(unused.isEmpty(), "Unused dimensions: ${unused}")
        plans
    }

    private StagePlan compileStage(String id, Map plans) {
        def used = [] as LinkedHashSet
        bindings[id].values().each { used.addAll(plans[it].dimensionNames) }
        mapReferences(templates[id]) { ref -> used.add(ref.dimension) }
        def unknown = used - dimensions.keySet()
        assertThat(unknown.isEmpty(), "Unknown dimensions at ${id}: ${unknown}")

        // Expand each inherited dimension once, even when it arrives along both arms of a diamond.
        def choices = [[:]]
        used.each { dim ->
            choices = choices.collectMany { row ->
                dimensions[dim].keySet().collect { label -> row + [(dim): label] }
                    .findAll { partial -> selections.any { compatible(partial, it) } }
            }
        }
        def runs = choices.collect { row ->
            def inputs = mapReferences(templates[id]) { ref ->
                def value = dimensions[ref.dimension][row[ref.dimension]]
                for (field in ref.fields) {
                    assertThat(value instanceof Map && value.containsKey(field), "Missing field ${field} in ${ref} at ${id}")
                    value = value[field]
                }
                value
            }
            // A producer is uniquely identified by its stage and its projection of this assignment.
            def deps = bindings[id].collectEntries { role, producer ->
                [(role): keyFor(producer, row.subMap(plans[producer].dimensionNames))]
            }
            new StageRun(keyFor(id, row), inputs, row, deps)
        }
        new StagePlan(id, used.toList(), new LinkedHashMap(bindings[id]), runs)
    }

    private static Map keyFor(String id, Map choices) {
        [stage: id, choices: choices]
    }

    private static boolean compatible(Map partial, Map selection) {
        selection.every { dim, label -> !partial.containsKey(dim) || partial[dim] == label }
    }

    private static Object mapReferences(value, Closure transform) {
        if (value instanceof DimensionReference) return transform(value)
        if (value instanceof List) return value.collect { mapReferences(it, transform) }
        if (value instanceof Map) return value.collectEntries { k, v -> [(k): mapReferences(v, transform)] }
        value
    }
}
