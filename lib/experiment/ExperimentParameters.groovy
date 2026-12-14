package experiment

import java.nio.file.Path
import static util.Assertions.*

class ExperimentParameters {
    final String name
    final Map dimensions
    final Map stages

    static ExperimentParameters read(Path path) {
        new ExperimentParameters(ExperimentFile.read(path))
    }

    ExperimentParameters(Map document) {
        assertOnlyKeys(document, ['name', 'dimensions', 'stages'], 'experiment parameters')
        assertNonBlank(document.name, 'Expected an experiment name')
        name = document.name
        dimensions = checkedMap(document.getOrDefault('dimensions', [:]), 'dimensions')
        stages = checkedMap(document.getOrDefault('stages', [:]), 'stages').collectEntries { id, parameters ->
            assertNonBlank(id, "Invalid stage id: ${id}")
            [(id): parseReferences(checkedMap(parameters, id))]
        }
    }

    private static Map checkedMap(value, String location) {
        assertThat(value instanceof Map, "Expected a map at ${location}")
        value
    }

    private static Object parseReferences(value) {
        if (value instanceof List) return value.collect { element -> parseReferences(element) }
        if (value instanceof Map) return value.collectEntries { k, v -> [(k): parseReferences(v)] }
        if (!(value instanceof String) || !value.contains('${')) return value

        def match = value =~ /^\$\{([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*)\}$/
        assertThat(match.matches(), "Expected a whole-value dimension reference: ${value}")
        def path = match.group(1).tokenize('.')

        return new DimensionReference(path.first(), path.tail())
    }
}
