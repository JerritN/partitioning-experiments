package experiment

import util.Assertions

class ExperimentSyntax {
    static boolean isName(value) {
        value instanceof String && !value.trim().isEmpty()
    }

    static boolean isIdentifier(value) {
        value instanceof String && value ==~ /[A-Za-z_][A-Za-z0-9_]*/
    }

    static boolean isLabel(value) {
        isName(value) || value instanceof Number || value instanceof Boolean
    }

    static Map normalizeChoices(name, choices) {
        if (choices instanceof Map) {
            Assertions.assertThat(!choices.isEmpty() && choices.keySet().every { isLabel(it) }, "Expected named choices for ${name}")
            return choices
        }
        Assertions.assertThat(choices instanceof List && !choices.empty && choices.every { isLabel(it) }, "Expected named choices or a nonempty list of labels for ${name}")
        Assertions.assertThat(choices.toSet().size() == choices.size(), "Duplicate choices in ${name}")
        choices.collectEntries { label -> [(label): label] }
    }

    static Object parseInputs(value) {
        if (value instanceof List) return value.collect { parseInputs(it) }
        if (value instanceof Map) return value.collectEntries { k, v -> [(k): parseInputs(v)] }
        if (!(value instanceof String) || !value.contains('${')) return value
        
        def match = value =~ /^\$\{([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*)\}$/
        Assertions.assertThat(match.matches(), "Expected a whole-value dimension reference: ${value}")
        def path = match.group(1).tokenize('.')
        
        return new DimensionReference(path.first(), path.tail())
    }
}
