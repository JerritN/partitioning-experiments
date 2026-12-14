package experiment

import static util.Assertions.*

/** One resolved run. Only explicitly bound artifacts are accessible to the stage. */
class StageRequest {
    private final PlannedRun run
    private final Map selected
    final StageInputs inputs

    StageRequest(PlannedRun run, Map artifacts, Map selected) {
        this.run = run
        this.selected = selected
        inputs = new StageInputs(run.key, artifacts)
    }

    Object getKey() { run.key }
    Map getParameters() { run.parameters }
    List selections(String output) { selected.getOrDefault(output, []) }

    /** Keep dependency role names intact for database references. */
    List metadataRow(Map fields) {
        def choices = util.SqlPlotResult.sortedJson(run.choices)
        [key, run.dependencies, util.SqlPlotResult.mergeFields(fields, [dimension_choices: choices])]
    }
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
