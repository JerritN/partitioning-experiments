package experiment

import groovy.transform.TupleConstructor

@TupleConstructor
class ExperimentPlan {
    final Map stages

    ExperimentExecution execution() { new ExperimentExecution(stages) }
}
