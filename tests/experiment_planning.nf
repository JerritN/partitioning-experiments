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
        new experiment.ExperimentParameters([name: 'unsupported', selections: [[:]]])
    }

    def nested = new experiment.ExperimentBuilder(new experiment.ExperimentParameters([
        name: 'nested', dimensions: [size: [small: [region: [count: 8]]]],
        stages: [regions: [counts: ['${size.region.count}']]]
    ]))
    def regions = nested.stage('regions')
    nested.compile().requests(regions).toList().view { requests ->
        assert requests.size() == 1
        assert requests.first().parameters.counts == [8]
        assert requests.first().metadataRow([:])[2].dimension_choices == '{"size":"small"}'
        'Nested references and dimension metadata passed'
    }
    def invalid = new experiment.ExperimentBuilder('invalid')
    expectInvalid('Duplicate choices') { invalid.dimension('size', [1, 1]) }
    invalid.dimension('size', [small: [count: 8]])
    invalid.stage('regions', defaults: [n: invalid.ref('size', 'missing')])
    expectInvalid('Missing field missing') { invalid.compile() }

    def inputs = new experiment.ExperimentParameters([name: 'diamond', dimensions: [graph: ['a','b']],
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
    def compiled = b.compile()
    expectInvalid('Missing output') { compiled.register(source, [wrong: 'name']) }
    expectInvalid('Invalid selection') { binary.out.files.select('partition').select('again') }
    expectInvalid('Register') { compiled.requests(sink) }
    def files = compiled.requests(binary).flatMap { request ->
        assert request.selections('files') == ['filter', 'partition']
        [tuple(request.key, 'partition', 'commit', 'binary'), tuple(request.key, 'filter', 'tool')]
    }
    compiled.register(binary, [files: files])
    expectInvalid('Duplicate') { compiled.register(binary, [files: files]) }
    compiled.register(source, [graph: compiled.requests(source).map { request ->
        assert request.parameters.options == [seed: 2, keep: true, threads: 1]
        tuple(request.key, request.parameters.path)
    }])
    compiled.register(sibling, [graph: compiled.requests(sibling).map { request ->
        tuple(request.key, request.parameters.path)
    }])
    compiled.register(filtered, [edges: compiled.requests(filtered).map { request ->
        assert request.inputs.executable == 'tool'
        assert request.inputs.graph == request.key.choices.graph
        tuple(request.key, request.metadataRow([:])[1].graph)
    }])
    compiled.requests(sink).toList().view { rows ->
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
