package experiment.dag

import experiment.ExperimentFile
import java.nio.file.Path
import static experiment.ExperimentSyntax.*
import static util.Assertions.*

class ExperimentInputs {
    final String name
    final Map dimensions
    final Map stages
    final List selections

    static ExperimentInputs read(Path path) {
        new ExperimentInputs(ExperimentFile.read(path))
    }

    ExperimentInputs(Map document) {
        assertOnlyKeys(document, ['name', 'dimensions', 'stages', 'selections'], 'experiment inputs')
        assertThat(isName(document.name), 'Expected an experiment name')
        name = document.name
        dimensions = checkedMap(document.getOrDefault('dimensions', [:]), 'dimensions')
        stages = checkedMap(document.getOrDefault('stages', [:]), 'stages').collectEntries { id, inputs ->
            assertThat(isName(id), "Invalid stage id: ${id}")
            [(id): parseInputs(checkedMap(inputs, id))]
        }
        def filters = document.getOrDefault('selections', [[:]])
        assertThat(filters instanceof List && !filters.isEmpty() && filters.every { it instanceof Map },
            'Expected a nonempty list of selection maps')
        selections = filters
    }

    Map stage(String id) {
        assertThat(stages.containsKey(id), "Missing inputs for stage ${id}")
        stages[id]
    }

    private static Map checkedMap(value, String location) {
        assertThat(value instanceof Map, "Expected a map at ${location}")
        value
    }
}
