workflow {
    def first = new experiment.PlannedRun('a', 'parent', [options: [nested: 1]], [:])
    def second = new experiment.PlannedRun('b', 'parent', [:], [:])
    def stage = new experiment.PlannedStage('child', 'tool', [first, second])
    stage.checkInputs(optional: [options: Map])
    def parents = channel.of(tuple([source: 'parent'], [1, 2]), tuple([source: 'unused'], [3]))
    stage.withParentOutput(parents) { key -> key.source }
        .map { run, payload -> tuple(run.key, payload) }
        .toList().view { rows ->
            assert rows == [['a', [1, 2]], ['b', [1, 2]]]
            'Stage channel checks passed'
        }

    def wide = channel.of(tuple('parent', [1, 2], 3))
    stage.withParentOutput(wide)
        .map { run, payload, count -> tuple(run.key, payload, count) }
        .toList().view { rows ->
            assert rows == [['a', [1, 2], 3], ['b', [1, 2], 3]]
            'Multi-column parent checks passed'
        }
}
