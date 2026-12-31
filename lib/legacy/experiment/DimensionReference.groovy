package legacy.experiment

import groovy.transform.Immutable
import static util.Assertions.*

@Immutable
class DimensionReference {
    List<String> segments = []

    DimensionReference propertyMissing(String name) { getAt(name) }

    DimensionReference getAt(String name) { new DimensionReference(segments + name) }

    Object resolve(Map dimensions, Map choices, String group) {
        def dimension = segments.first()
        def value = dimensions[dimension][choices[dimension]]
        for (field in segments.tail()) {
            assertThat(value instanceof Map && value.containsKey(field),
                "Missing field ${field} in ${segments.join('.')} at ${group}")
            value = value[field]
        }
        value
    }
}
