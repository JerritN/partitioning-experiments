package experiment

import groovy.transform.TupleConstructor

@TupleConstructor
class PlannedRun {
    final Object key
    final Map parameters
    final Map choices
    final Map dependencies
}
