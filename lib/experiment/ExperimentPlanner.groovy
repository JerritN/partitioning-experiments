package experiment

import groovy.transform.TupleConstructor
import static util.Assertions.*

@TupleConstructor
class ExperimentPlanner {
    final Map dimensions
    final Map templates
    final Map bindings

    ExperimentPlan compile() {
        Map<String, StagePlan> plans = [:]
        def pending = templates.keySet().toList()
        while (pending) {
            def id = pending.find { plans.keySet().containsAll(bindings[it].values()*.stage) }
            assertThat(id != null, "Cyclic stage dependencies among ${pending}")
            plans[id] = compileStage(id, plans)
            pending.removeElement(id)
        }
        def unused = dimensions.keySet() - plans.values().collectMany { it.dimensionNames }.toSet()
        assertThat(unused.isEmpty(), "Unused dimensions: ${unused}")
        new ExperimentPlan(plans)
    }

    private StagePlan compileStage(String id, Map plans) {
        def used = [] as LinkedHashSet
        bindings[id].values().each { used.addAll(plans[it.stage].dimensionNames) }
        mapReferences(templates[id]) { ref -> used.add(ref.dimension) }
        def unknown = used - dimensions.keySet()
        assertThat(unknown.isEmpty(), "Unknown dimensions at ${id}: ${unknown}")

        // Expand each inherited dimension once, even when it arrives along both arms of a diamond.
        def choices = [[:]]
        used.each { dim ->
            choices = choices.collectMany { row ->
                dimensions[dim].keySet().collect { label -> row + [(dim): label] }
            }
        }
        def runs = choices.collect { row ->
            def parameters = mapReferences(templates[id]) { ref ->
                def value = dimensions[ref.dimension][row[ref.dimension]]
                for (field in ref.fields) {
                    assertThat(value instanceof Map && value.containsKey(field), "Missing field ${field} in ${ref} at ${id}")
                    value = value[field]
                }
                value
            }
            // A producer is uniquely identified by its stage and its projection of this assignment.
            def deps = bindings[id].collectEntries { role, producer ->
                [(role): keyFor(producer.stage, row.subMap(plans[producer.stage].dimensionNames))]
            }
            new StageRun(keyFor(id, row), parameters, row, deps)
        }
        new StagePlan(id, used.toList(), new LinkedHashMap(bindings[id]), runs)
    }

    private static Map keyFor(String id, Map choices) {
        [stage: id, choices: choices]
    }

    private static Object mapReferences(value, Closure transform) {
        if (value instanceof DimensionReference) return transform(value)
        if (value instanceof List) return value.collect { mapReferences(it, transform) }
        if (value instanceof Map) return value.collectEntries { k, v -> [(k): mapReferences(v, transform)] }
        value
    }
}
