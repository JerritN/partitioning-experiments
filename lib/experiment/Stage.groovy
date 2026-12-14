package experiment

import groovy.transform.Immutable
import static experiment.ExperimentSyntax.*
import static util.Assertions.*

/** A handle for wiring stages before any channels exist. */
@Immutable
class Stage {
    String id

    StageOutputs getOut() { new StageOutputs(id) }
}

@groovy.transform.TupleConstructor(includeFields=true)
class StageOutputs {
    private final String producer

    StageOutput propertyMissing(String name) {
        assertThat(isIdentifier(name), "Invalid output name: ${name}")
        new StageOutput(producer, name, null)
    }
}

@Immutable
class StageOutput {
    String stage
    String name
    String selection

    StageOutput select(String label) {
        assertThat(selection == null && isName(label), "Invalid selection for ${stage}.${name}: ${label}")
        new StageOutput(stage, name, label)
    }
}
