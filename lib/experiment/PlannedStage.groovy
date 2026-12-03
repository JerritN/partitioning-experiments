package experiment

import groovy.transform.Canonical
import nextflow.Channel
import util.Assertions

@Canonical
class PlannedStage {
    final String id
    final String tool
    final List<PlannedRun> runs

    @Lazy private volatile Map runsByKey = runs.collectEntries { run -> [(run.key): run] }

    PlannedRun runForKey(Object key) {
        PlannedRun run = runsByKey[key]
        Assertions.assertThat(run != null, "Unknown run in ${id}: ${key}")
        return run
    }

    /** Validate resolved top-level fields. Tool-specific options inside maps stay opaque. */
    void checkInputs(Map schema) {
        Map required = schema.get('required', [:])
        Map optional = schema.get('optional', [:])
        Map types = required + optional
        runs.each { run ->
            String where = "${id}.inputs for ${run.choices}"
            Assertions.assertOnlyKeys(run.inputs, types.keySet() as List, where)
            required.each { name, type ->
                Assertions.assertThat(run.inputs.containsKey(name), "Missing ${where}.${name}")
            }
            run.inputs.each { name, value ->
                Assertions.assertThat(types[name].isInstance(value), "Expected ${types[name].simpleName} at ${where}.${name}")
            }
        }
    }

    /** Pair each child with its parent's payload. Several children may consume one output. */
    def withParentOutput(outputs, Closure parentKeyOf = { key -> key }) {
        def children = Channel.fromList(runs.groupBy { it.parentKey }.collect { key, group -> [key, group] })
        def parents = outputs.map { item -> [parentKeyOf(item[0]), item.tail()] }
        return children.join(parents, remainder: true, failOnDuplicate: true)
            .flatMap { key, group, payload ->
                if (group == null) return []
                Assertions.assertThat(payload != null, "Missing parent output for ${id}: ${key}")
                group.collect { child -> [child] + payload }
            }
    }
}
