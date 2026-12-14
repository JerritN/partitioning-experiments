package experiment

import groovy.transform.TupleConstructor
import nextflow.Channel
import static util.Assertions.*

@TupleConstructor
class StagePlan {
    final String id
    final List dimensionNames
    final Map producers
    final List<StageRun> runs

    def requestsWith(Map channels, Map selections) {
        assertThat(channels.keySet() == producers.keySet(), "Expected channels for ${id}: ${producers.keySet()}")
        def requests = Channel.fromList(runs).map { run -> [run.key, run, [:]] }
        producers.keySet().each { role ->
            def consumers = runs.groupBy { it.dependencies[role] }
            def needed = Channel.fromList(consumers.collect { key, group -> [key, group] })
            def values = channels[role].map { item ->
                assertThat(item instanceof List && item.size() >= 2, "Expected keyed output for ${id}.${role}")
                [item[0], item.size() == 2 ? item[1] : item.tail()]
            }
            def byRun = needed.join(values, remainder: true, failOnDuplicate: true)
                .flatMap { producerKey, group, payload ->
                    if (group == null) return []
                    assertThat(payload != null, "Missing ${id}.${role} producer run: ${producerKey}")
                    group.collect { run -> [run.key, payload] }
                }
            requests = requests.join(byRun, failOnDuplicate: true, failOnMismatch: true)
                .map { key, run, resolved, payload -> [key, run, resolved + [(role): payload]] }
        }
        requests.map { key, run, resolved -> new StageRequest(run, resolved, selections) }
    }
}
