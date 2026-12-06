package experiment.dag

import groovy.transform.TupleConstructor
import nextflow.Channel
import static util.Assertions.*

@TupleConstructor
class StagePlan {
    final String id
    final List dimensionNames
    final Map producers
    final List<StageRun> runs

    /** Resolve declared roles from the workflow's registry of primary stage outputs. */
    def requestsFrom(Map outputs) {
        requestsWith(producers.collectEntries { role, producer ->
            assertThat(outputs.containsKey(producer), "Missing channel for ${id}.${role} from ${producer}")
            [(role): outputs[producer]]
        })
    }

    /** Project resolved runs directly into the tuple expected by a single consumer. */
    def requestsFrom(Map outputs, Closure project) {
        requestsFrom(outputs).map(project)
    }

    /** Emit (run, valuesByRole). Each role retains the producer tuple's entire payload as a list. */
    def requestsWith(Map channels = [:]) {
        assertThat(channels.keySet() == producers.keySet(), "Expected channels for ${id}: ${producers.keySet()}")
        def requests = Channel.fromList(runs).map { run -> [run.key, run, [:]] }
        producers.keySet().each { role ->
            def consumers = runs.groupBy { it.dependencies[role] }
            def needed = Channel.fromList(consumers.collect { key, group -> [key, group] })
            def values = channels[role].map { item -> [item[0], item.tail()] }
            def byRun = needed.join(values, remainder: true, failOnDuplicate: true)
                .flatMap { producerKey, group, payload ->
                    if (group == null) return []
                    assertThat(payload != null, "Missing ${id}.${role} producer run: ${producerKey}")
                    group.collect { run -> [run.key, payload] }
                }
            requests = requests.join(byRun, failOnDuplicate: true, failOnMismatch: true)
                .map { key, run, resolved, payload -> [key, run, resolved + [(role): payload]] }
        }
        requests.map { key, run, resolved -> [run, resolved] }
    }
}
