def expectInvalid(message, Closure action) {
    try {
        action.call()
    } catch (IllegalArgumentException ex) {
        assert ex.message.contains(message)
        return
    }
    throw new AssertionError("Expected failure containing: ${message}")
}

workflow {
    def cyclic = new experiment.dag.ExperimentBuilder('cycle')
    def a = cyclic.stage('a')
    def bStage = cyclic.stage('b')
    cyclic.bind(a, input: bStage)
    cyclic.bind(bStage, input: a)
    expectInvalid('Cyclic') { cyclic.compile() }

    def selection = new experiment.dag.ExperimentInputs([name: 'selected',
        dimensions: [left: [1,2], right: [3,4]],
        stages: [a: [x: '${left}'], b: [x: '${right}']],
        selections: [[left: 1, right: 3], [left: 2, right: 4]]])
    def selected = new experiment.dag.ExperimentBuilder(selection)
    selected.stage('a', selection.stage('a'))
    expectInvalid('Unknown YAML stages') { selected.compile() }
    selected.stage('b', selection.stage('b'))
    selected.stage('combined')
    selected.bind('combined', left: 'a', right: 'b')
    assert selected.compile().combined.runs*.choices == [[left:1,right:3],[left:2,right:4]]

    def inputs = new experiment.dag.ExperimentInputs([name: 'diamond', dimensions: [graph: ['a','b']],
        stages: [source: [path: '${graph}']]])
    def b = new experiment.dag.ExperimentBuilder(inputs)
    b.dimension('rep', [1,2])
    def sink = b.stage('sink', [rep: b.ref('rep')])
    def source = b.stage('source', inputs.stage('source'))
    def filtered = b.stage('filter')
    def sibling = b.stage('independent', [path: b.ref('graph')])
    def binary = b.stage('build', [revision: 'HEAD'])
    b.bind(filtered, graph: source)
    b.bind(sink, graph: source, edges: filtered, sibling: sibling, executable: binary)
    def plan = b.compile()
    assert plan.sink.runs.size() == 4
    assert plan.build.runs.size() == 1
    def joined = plan.sink.requestsWith([
        graph: channel.fromList(plan.source.runs).map { run -> tuple(run.key, run.inputs.path) },
        edges: channel.fromList(plan.filter.runs).map { run -> tuple(run.key, run.dependencies.graph) },
        sibling: channel.fromList(plan.independent.runs).map { run -> tuple(run.key, run.inputs.path) },
        executable: channel.of(tuple(plan.build.runs.first().key, 'commit', 'binary'))
    ])
    joined.toList().view { rows ->
        assert rows.size() == 4
        assert rows.every { run, values ->
            values.edges == [run.dependencies.graph] && values.graph == [run.choices.graph] &&
                values.sibling == values.graph && values.executable == ['commit','binary']
        }
        'Diamond, shared dimensions, singleton and repetition checks passed'
    }
}
