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
    def cyclic = new experiment.ExperimentBuilder('cycle')
    def a = cyclic.stage('a')
    def bStage = cyclic.stage('b')
    cyclic.bind(a, input: bStage.out.data)
    cyclic.bind(bStage, input: a.out.data)
    expectInvalid('Cyclic') { cyclic.compile() }

    expectInvalid('selections') {
        new experiment.ExperimentInputs([name: 'unsupported', selections: [[:]]])
    }

    def inputs = new experiment.ExperimentInputs([name: 'diamond', dimensions: [graph: ['a','b']],
        stages: [source: [path: '${graph}', options: [seed: 2, threads: 8]]]])
    def b = new experiment.ExperimentBuilder(inputs)
    b.dimension('rep', [1,2])
    def sink = b.stage('sink', overrides: [rep: b.ref('rep')])
    def source = b.stage('source', defaults: [options: [seed: 1, keep: true, threads: b.ref('unknown')]],
        overrides: [options: [threads: 1]])
    def filtered = b.stage('filter')
    def sibling = b.stage('independent', defaults: [path: b.ref('graph')])
    def binary = b.stage('build', defaults: [revision: 'HEAD'])
    b.bind(filtered, graph: source.out.graph, executable: binary.out.files.select('filter'))
    b.bind(sink, graph: source.out.graph, edges: filtered.out.edges, sibling: sibling.out.graph,
        executable: binary.out.files.select('partition'))
    def plan = b.compile()
    assert plan.stages.build.runs.size() == 1
    expectInvalid('Missing output') { plan.execution().register(source, [wrong: 'name']) }
    expectInvalid('Invalid selection') { binary.out.files.select('partition').select('again') }
    def execution = plan.execution()
    expectInvalid('Register') { execution.requests(sink) }
    def files = execution.requests(binary).flatMap { request ->
        assert request.selections('files') == ['filter', 'partition']
        [tuple(request.key, 'partition', 'commit', 'binary'), tuple(request.key, 'filter', 'tool')]
    }
    execution.register(binary, [files: files])
    expectInvalid('Duplicate') { execution.register(binary, [files: files]) }
    execution.register(source, [graph: execution.requests(source).map { request ->
        assert request.parameters.options == [seed: 2, keep: true, threads: 1]
        tuple(request.key, request.parameters.path)
    }])
    execution.register(sibling, [graph: execution.requests(sibling).map { request ->
        tuple(request.key, request.parameters.path)
    }])
    execution.register(filtered, [edges: execution.requests(filtered).map { request ->
        assert request.inputs.executable == 'tool'
        assert request.inputs.graph == request.key.choices.graph
        tuple(request.key, request.metadataRow([:])[1].graph)
    }])
    execution.requests(sink).toList().view { rows ->
        assert rows.size() == 4
        assert rows.every { request ->
            def values = request.inputs
            values.edges == request.metadataRow([:])[1].graph && values.graph == request.key.choices.graph &&
                values.sibling == values.graph && values.executable == ['commit','binary'] &&
                values.optional('missing', []) == []
        }
        expectInvalid('Missing input') { rows.first().inputs.missing }
        'Named outputs, merged parameters, shared dimensions and repeated runs passed'
    }
}
