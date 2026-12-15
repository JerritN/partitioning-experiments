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
    def spec = new experiment.ExperimentParameters([name: 'ensemble',
        dimensions: [graph: [a:'a.graph', b:'b.graph'], seed:[3,1,2], size:[two:[n:2], three:[n:3]]],
        parameters: [graphs:[path:'${graph}'], samples:[seed:'${seed}', path:'${graph}', options:[threads:2]],
            sizes:[limits:['${size.n}']], other:[unused:'${missing}']]])
    def graphs = spec.parameters('graphs')
    def samples = spec.parameters('samples', defaults:[options:[keep:true, threads:spec.ref('unknown')]],
        overrides:[options:[threads:1]])
    def input = graphs.join(samples)
    def outputs = input.tuples('graphs.params', 'samples.params').map { key, graph, sample ->
        assert graph.path == sample.path && sample.options == [keep:true, threads:1]
        tuple(key, sample.seed)
    }
    def extended = input.extend('samples.value': outputs)
    def grouped = extended.join(spec.parameters('sizes'))
        .where { row -> row.key.seed <= row['sizes.params'].limits.first() }
        .select('samples.value').rename('samples.value':'values').collectOver('seed')
    assert grouped.dimensions == ['graph','size'].toSet()
    grouped.join(graphs).rows.toList().view { rows ->
        assert rows.size() == 4
        assert rows.every { row -> row['values'] == (row.key.size == 'two' ? [1,2] : [1,2,3]) }
        'Seed subsets, ordered grouping and projection passed'
    }

    def tools = relation.Relation.dimension('tool', [old:'a', current:'b'])
    def selected = tools.fix(tool:'current').rename(tool:'binary')
    def left = input.drop('graphs.params').join(selected)
    def right = graphs.join(spec.dimension('size'))
    left.join(right).rows.toList().view { rows ->
        assert rows.size() == 12 && rows.every { row -> row['binary'] == 'b' }
        'Partially overlapping dimensions and fixed inputs passed'
    }
    def legacy = new experiment.ExperimentParameters([name:'legacy', stages:[constant:[value:42]]])
    legacy.parameters('constant').rows.toList().view { rows ->
        assert rows.size() == 1 && rows.first().key == [:] && rows.first()['constant.params'].value == 42
        'Legacy constant parameters passed'
    }
    expectInvalid('duplicate') { graphs.join(graphs) }
    expectInvalid('Unknown columns') { graphs.tuples('missing') }
    expectInvalid('Unknown dimension') { spec.parameters('other') }
    expectInvalid('Duplicate choices') { new experiment.ExperimentParameters([name:'bad', dimensions:[x:[1,1]]]) }
    expectInvalid('legacy') { new experiment.ExperimentParameters([name:'bad', stages:[:], parameters:[:]]) }
}
