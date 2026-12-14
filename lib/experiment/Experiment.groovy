package experiment

import nextflow.Channel
import static util.Assertions.*

/** Connect named Nextflow outputs to the runs planned for each stage. */
class Experiment {
    private final Map<String, StagePlan> plans
    private final Map requestedOutputs
    private final Map<OutputReference, Object> channels = [:]
    private final Set registered = [] as Set

    Experiment(Map<String, StagePlan> plans) {
        this.plans = plans
        requestedOutputs = plans.values()
            .collectMany { plan -> plan.bindings.values().toList() }
            .unique()
            .groupBy { output -> output.stage }
    }

    void register(Stage stage, outputs) {
        assertThat(plans.containsKey(stage.id), "Unknown stage: ${stage.id}")
        assertThat(!registered.contains(stage.id), "Duplicate registration: ${stage.id}")
        def resolved = requestedOutputs.getOrDefault(stage.id, []).collectEntries { output ->
            def stream = outputs."${output.name}"
            assertThat(stream != null, "Missing output ${stage.id}.${output.name}")
            [(output): output.selection == null ? stream : select(stream, output.selection)]
        }
        channels.putAll(resolved)
        registered.add(stage.id)
    }

    def requests(Stage stage) {
        def plan = plans[stage.id]
        assertThat(plan != null, "Unknown stage: ${stage.id}")
        def selections = requestedSelections(stage.id)
        def requests = Channel.fromList(plan.runs).map { run -> [run.key, run, [:]] }
        plan.bindings.each { role, output ->
            assertThat(channels.containsKey(output), "Register ${output.stage} before requesting ${stage.id}.${role}")
            def artifacts = resolveDependency(plan, role, channels[output])
            requests = requests.join(artifacts, failOnDuplicate: true, failOnMismatch: true)
                .map { key, run, inputs, artifact -> [key, run, inputs + [(role): artifact]] }
        }
        requests.map { _key, run, inputs -> new StageRequest(run, inputs, selections) }
    }

    private Map requestedSelections(String stageId) {
        requestedOutputs.getOrDefault(stageId, [])
            .findAll { output -> output.selection != null }
            .groupBy { output -> output.name }
            .collectEntries { name, refs -> [(name): refs*.selection.sort().asImmutable()] }
    }

    /** Match each producer once, then emit the artifact for every consuming run. */
    private static def resolveDependency(StagePlan plan, String role, stream) {
        def consumers = plan.runs.groupBy { run -> run.dependencies[role] }
        def needed = Channel.fromList(consumers.collect { key, runs -> [key, runs] })
        def values = stream.map { item ->
            assertThat(item instanceof List && item.size() >= 2, "Expected keyed output for ${plan.id}.${role}")
            [item[0], item.size() == 2 ? item[1] : item.tail()]
        }
        needed.join(values, remainder: true, failOnDuplicate: true)
            .flatMap { producerKey, runs, artifact ->
                if (runs == null) return []
                assertThat(artifact != null, "Missing ${plan.id}.${role} producer run: ${producerKey}")
                runs.collect { run -> [run.key, artifact] }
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
