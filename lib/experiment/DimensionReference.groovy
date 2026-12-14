package experiment

import groovy.transform.Immutable
import static util.Assertions.*

@Immutable
class DimensionReference {
    String dimension
    List<String> fields = []

    Object resolve(Map dimensions, Map choices, String stageId) {
        def value = dimensions[dimension][choices[dimension]]
        for (field in fields) {
            assertThat(value instanceof Map && value.containsKey(field),
                "Missing field ${field} in ${dimension}.${fields.join('.')} at ${stageId}")
            value = value[field]
        }
        value
    }
}
