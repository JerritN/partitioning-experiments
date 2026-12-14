package experiment

import static util.Assertions.*

/** One resolved run. Only explicitly bound artifacts are accessible to the stage. */
class StageRequest {
    private final StageRun run
    private final Map selected
    final StageInputs inputs

    StageRequest(StageRun run, Map artifacts, Map selected) {
        this.run = run
        this.selected = selected
        inputs = new StageInputs(run.key, artifacts)
    }

    Object getKey() { run.key }
    Map getParameters() { run.parameters }
    List selections(String output) { selected.getOrDefault(output, []) }
    List metadataRow(Map fields) { run.metadataRow(fields) }
}

@groovy.transform.TupleConstructor(includeFields=true)
class StageInputs {
    private final Object key
    private final Map values

    Object propertyMissing(String role) {
        assertThat(values.containsKey(role), "Missing input '${role}' for ${key}, available: ${values.keySet()}")
        values[role]
    }

    Object optional(String role, Object fallback = null) {
        values.getOrDefault(role, fallback)
    }
}
