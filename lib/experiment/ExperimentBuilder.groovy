package experiment

import static util.Assertions.*

/** Workflow-owned stage declarations. Stage handles refer to named outputs. */
class ExperimentBuilder {
    final String name
    private final Map dimensions = [:]
    private final Map templates = [:]
    private final Map bindings = [:]
    private final Map suppliedStages

    ExperimentBuilder(String name) {
        this(new ExperimentParameters([name: name]))
    }

    ExperimentBuilder(ExperimentParameters parameters) {
        name = parameters.name
        suppliedStages = parameters.stages
        parameters.dimensions.each { dim, choices -> dimension(dim, choices) }
    }

    void dimension(String name, choices) {
        assertIdentifier(name, "Invalid dimension name: ${name}")
        assertThat(!dimensions.containsKey(name), "Duplicate dimension: ${name}")
        dimensions[name] = normalizeChoices(name, choices)
    }

    private static Map normalizeChoices(String name, choices) {
        def labels = choices instanceof Map ? choices.keySet() : choices
        assertThat((choices instanceof Map || choices instanceof List) && !labels.isEmpty(),
            "Expected named choices or a nonempty list of labels for ${name}")
        labels.each { label ->
            if (!(label instanceof Number || label instanceof Boolean)) {
                assertNonBlank(label, "Invalid choice label in ${name}: ${label}")
            }
        }
        if (choices instanceof Map) return choices
        assertThat(labels.toSet().size() == labels.size(), "Duplicate choices in ${name}")
        labels.collectEntries { label -> [(label): label] }
    }

    DimensionReference ref(String dimension, String... fields) {
        new DimensionReference(dimension, fields.toList())
    }

    Stage stage(Map options = [:], String id) {
        assertNonBlank(id, "Invalid stage id: ${id}")
        assertThat(!templates.containsKey(id), "Duplicate stage id: ${id}")
        assertOnlyKeys(options, ['defaults', 'overrides'], id)
        def parameters = merge(options.getOrDefault('defaults', [:]), suppliedStages.getOrDefault(id, [:]))
        templates[id] = merge(parameters, options.getOrDefault('overrides', [:]))
        bindings[id] = [:]
        new Stage(id)
    }

    // Merge before discovering dimensions so replaced references create no extra runs.
    private static Map merge(Map base, Map changes) {
        def result = new LinkedHashMap(base)
        changes.each { key, value ->
            result[key] = value instanceof Map && base[key] instanceof Map ? merge(base[key], value) : value
        }
        result
    }

    // Groovy passes named arguments as the first parameter.
    void bind(Map roles, Stage handle) {
        def consumer = handle.id
        assertThat(templates.containsKey(consumer), "Unknown consumer: ${consumer}")
        roles.each { role, producer ->
            assertIdentifier(role, "Invalid input role: ${role}")
            assertThat(producer instanceof OutputReference && templates.containsKey(producer.stage), "Unknown producer: ${producer}")
            assertThat(!bindings[consumer].containsKey(role), "Duplicate binding: ${consumer}.${role}")
            bindings[consumer][role] = producer
        }
    }

    Experiment compile() {
        def unknown = suppliedStages.keySet() - templates.keySet()
        assertThat(unknown.isEmpty(), "Unknown YAML stages: ${unknown}")
        new ExperimentPlanner(dimensions, templates, bindings).compile()
    }
}
