package experiment

import groovy.transform.TupleConstructor

@TupleConstructor
class StagePlan {
    final String id
    final List dimensionNames
    final Map bindings
    final List<PlannedRun> runs
}
