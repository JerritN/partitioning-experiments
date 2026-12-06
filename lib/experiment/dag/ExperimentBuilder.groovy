package experiment.dag

import experiment.DimensionReference
import static experiment.ExperimentSyntax.*
import static util.Assertions.*

/** Workflow-owned stage declarations. A stage ID is its handle, including in bindings. */
class ExperimentBuilder {
    final String name
    private final Map dimensions = [:]
    private final Map templates = [:]
    private final Map bindings = [:]
    private final Set suppliedStages
    private final List selections

    ExperimentBuilder(String name) {
        this(new ExperimentInputs([name: name]))
    }

    ExperimentBuilder(ExperimentInputs inputs) {
        name = inputs.name
        suppliedStages = inputs.stages.keySet().toSet()
        selections = inputs.selections
        inputs.dimensions.each { dim, choices -> dimension(dim, choices) }
    }

    void dimension(String name, choices) {
        assertThat(isIdentifier(name), "Invalid dimension name: ${name}")
        assertThat(!dimensions.containsKey(name), "Duplicate dimension: ${name}")
        dimensions[name] = normalizeChoices(name, choices)
    }

    DimensionReference ref(String dimension, String... fields) {
        new DimensionReference(dimension, fields.toList())
    }

    String stage(String id, Map inputs = [:]) {
        assertThat(isName(id) && !templates.containsKey(id), "Invalid or duplicate stage id: ${id}")
        templates[id] = inputs
        bindings[id] = [:]
        id
    }

    // Groovy passes named arguments as the first parameter.
    void bind(Map roles, String consumer) {
        assertThat(templates.containsKey(consumer), "Unknown consumer: ${consumer}")
        roles.each { role, producer ->
            assertThat(isIdentifier(role), "Invalid input role: ${role}")
            assertThat(templates.containsKey(producer), "Unknown producer: ${producer}")
            assertThat(!bindings[consumer].containsKey(role), "Duplicate binding: ${consumer}.${role}")
            bindings[consumer][role] = producer
        }
    }

    Map<String, StagePlan> compile() {
        def unknown = suppliedStages - templates.keySet()
        assertThat(unknown.isEmpty(), "Unknown YAML stages: ${unknown}")
        selections.each { selection ->
            selection.each { dim, label ->
                assertThat(dimensions[dim]?.containsKey(label) == true, "Unknown selection: ${dim}=${label}")
            }
        }
        new DagCompiler(dimensions, templates, bindings, selections).compile()
    }
}
