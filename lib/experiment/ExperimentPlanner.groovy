package experiment

import groovy.transform.TupleConstructor
import static util.Assertions.*

@TupleConstructor
class ExperimentPlanner {
    final Map dimensions
    final Map templates
    final Map bindings

    Experiment compile() {
        Map<String, StagePlan> plans = [:]
        def pending = templates.keySet().toList()
        while (pending) {
            def id = pending.find { stageId ->
                bindings[stageId].values().every { output -> plans.containsKey(output.stage) }
            }
            assertThat(id != null, "Cyclic stage dependencies among ${pending}")
            plans[id] = compileStage(id, plans)
            pending.removeElement(id)
        }
        def unused = dimensions.keySet() - plans.values().collectMany { plan -> plan.dimensionNames }.toSet()
        assertThat(unused.isEmpty(), "Unused dimensions: ${unused}")
        new Experiment(plans)
    }

    private StagePlan compileStage(String id, Map plans) {
        def used = [] as LinkedHashSet
        bindings[id].values().each { output -> used.addAll(plans[output.stage].dimensionNames) }
        mapReferences(templates[id]) { ref -> used.add(ref.dimension) }
        def unknown = used - dimensions.keySet()
        assertThat(unknown.isEmpty(), "Unknown dimensions at ${id}: ${unknown}")

        def runs = combinations(used).collect { choices ->
            def parameters = mapReferences(templates[id]) { ref -> ref.resolve(dimensions, choices, id) }
            // Only the producer's dimensions participate in its key.
            def dependencies = bindings[id].collectEntries { role, output ->
                def producer = plans[output.stage]
                [(role): keyFor(producer.id, choices.subMap(producer.dimensionNames))]
            }
            new PlannedRun(keyFor(id, choices), parameters, choices, dependencies)
        }
        new StagePlan(id, used.toList(), new LinkedHashMap(bindings[id]), runs)
    }

    private List combinations(Set names) {
        def combinations = [[:]]
        names.each { name ->
            combinations = combinations.collectMany { choices ->
                dimensions[name].keySet().collect { label -> choices + [(name): label] }
            }
        }
        combinations
    }

    private static Map keyFor(String id, Map choices) {
        [stage: id, choices: choices]
    }

    private static Object mapReferences(value, Closure transform) {
        if (value instanceof DimensionReference) return transform(value)
        if (value instanceof List) return value.collect { element -> mapReferences(element, transform) }
        if (value instanceof Map) return value.collectEntries { k, v -> [(k): mapReferences(v, transform)] }
        value
    }
}
