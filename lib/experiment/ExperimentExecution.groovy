package experiment

import static util.Assertions.*

/** Connect named Nextflow emits without passing the registry into task requests. */
class ExperimentExecution {
    private final Map plans
    private final Map requested
    private final Map channels = [:]
    private final Set registered = [] as Set

    ExperimentExecution(Map plans) {
        this.plans = plans
        requested = plans.values().collectMany { it.producers.values().toList() }.unique().groupBy { it.stage }
    }

    def requests(Stage stage) {
        def plan = plans[stage.id]
        assertThat(plan != null, "Unknown stage: ${stage.id}")
        def inputs = plan.producers.collectEntries { role, output ->
            assertThat(channels.containsKey(output), "Register ${output.stage} before requesting ${stage.id}.${role}")
            [(role): channels[output]]
        }
        def selections = requested.getOrDefault(stage.id, []).findAll { it.selection != null }
            .groupBy { it.name }.collectEntries { name, refs -> [(name): refs*.selection.sort().asImmutable()] }
        plan.requestsWith(inputs, selections)
    }

    void register(Stage stage, outputs) {
        assertThat(plans.containsKey(stage.id), "Unknown stage: ${stage.id}")
        assertThat(registered.add(stage.id), "Duplicate registration: ${stage.id}")
        requested.getOrDefault(stage.id, []).each { ref ->
            def stream = outputs."${ref.name}"
            assertThat(stream != null, "Missing output ${stage.id}.${ref.name}")
            channels[ref] = ref.selection == null ? stream : select(stream, ref.selection)
        }
    }

    /** Strip only the label, keeping the producer key and any remaining payload. */
    private static def select(stream, String label) {
        stream.filter { item ->
            assertThat(item instanceof List && item.size() >= 3, "Expected (key, label, value) for '${label}'")
            item[1] == label
        }.map { item -> [item[0]] + item.drop(2) }
    }
}
