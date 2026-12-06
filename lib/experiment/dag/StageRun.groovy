package experiment.dag

import groovy.transform.TupleConstructor

@TupleConstructor
class StageRun {
    final Object key
    final Map inputs
    final Map choices
    final Map dependencies
}
