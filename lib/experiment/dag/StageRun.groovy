package experiment.dag

import groovy.transform.TupleConstructor

@TupleConstructor
class StageRun {
    final Object key
    final Map inputs
    final Map choices
    final Map dependencies

    /** Keyed metadata with the same dependency role names used by the stage request. */
    List metadataRow(Map fields) {
        [key, dependencies, util.SqlPlotResult.mergeFields(fields, [dimension_choices: util.SqlPlotResult.sortedJson(choices)])]
    }
}
