package experiment

import groovy.transform.Immutable
import static util.Assertions.*

/** A handle for wiring stages before any channels exist. */
@Immutable
class Stage {
    String id

    OutputReferences getOut() { new OutputReferences(id) }
}

@groovy.transform.TupleConstructor(includeFields=true)
class OutputReferences {
    private final String producer

    OutputReference propertyMissing(String name) {
        assertIdentifier(name, "Invalid output name: ${name}")
        new OutputReference(producer, name, null)
    }
}

@Immutable
class OutputReference {
    String stage
    String name
    String selection

    OutputReference select(String label) {
        assertThat(selection == null, "Invalid selection for ${stage}.${name}: already selected")
        assertNonBlank(label, "Invalid selection for ${stage}.${name}: ${label}")
        new OutputReference(stage, name, label)
    }
}
