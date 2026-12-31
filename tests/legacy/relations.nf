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
    def col = new legacy.relation.Column()
    def spec = new legacy.experiment.ExperimentParameters([name: 'ensemble',
        dimensions: [graph: [a:'a.graph', b:'b.graph'], seed:[3,1,2], size:[two:[n:2], three:[n:3]]],
        parameters: [graphs:[path:'${graph}'], samples:[seed:'${seed}', path:'${graph}', options:[threads:2]],
            sizes:[limits:['${size.n}']], other:[unused:'${missing}']]])
    def graphs = spec.parameters('graphs')
    def samples = spec.parameters('samples', defaults:[options:[keep:true, threads:spec.dim.unknown]],
        overrides:[options:[threads:1]])
    def input = graphs.join(samples)
    def outputs = input.tuples(col.graphs, col.samples).map { key, graph, sample ->
        assert graph.path == sample.path && sample.options == [keep:true, threads:1]
        tuple(key, sample.seed)
    }
    def extended = input.attach(col.samples.value.from(outputs))
    def grouped = extended.join(spec.parameters('sizes'))
        .where { row -> row.key.seed <= row.sizes.limits.first() }
        .collectOver('seed', col.samples.value)
    assert grouped.dimensions == ['graph','size'].toSet()
    grouped.join(graphs).rows.toList().view { rows ->
        assert rows.size() == 4
        assert rows.every { row -> row.samples.value == (row.key.size == 'two' ? [1,2] : [1,2,3]) }
        'Seed subsets, ordered grouping and projection passed'
    }

    def tools = legacy.relation.Relation.dimension('tool', [old:'a', current:'b'])
    def selected = tools.fix(tool:'current').rename(col.binary.from(col.tool))
    def left = input.drop(col.graphs).join(selected)
    def right = graphs.join(spec.dimension('size'))
    left.join(right).rows.toList().view { rows ->
        assert rows.size() == 12 && rows.every { row -> row.binary == 'b' }
        'Partially overlapping dimensions and fixed inputs passed'
    }
    def legacySpec = new legacy.experiment.ExperimentParameters([name:'legacy', stages:[constant:[value:42]]])
    legacySpec.parameters('constant').rows.toList().view { rows ->
        assert rows.size() == 1 && rows.first().key == [:] && rows.first().constant.value == 42
        'Legacy constant parameters passed'
    }
    def nested = legacy.relation.Relation.constant([a:[b:[v:1, keep:2]], c:[v:3]])
    def moved = nested.project(col.c.v.from(col.a.b.v), col.a.b.v.from(col.c.v), col.a.b.keep)
    moved.extend(col.c.sum.from { row -> row.c.v + row.a.b.v })
        .drop(col.a.b.keep)
        .join(legacy.relation.Relation.constant([c:[other:5]]))
        .tuples(col.c, [list:[col.a.b.v, 'literal', false]]).view { key, c, data ->
            assert key == [:] && c == [v:1, sum:4, other:5] && data.list == [3,'literal',false]
            'Nested projection, extension, drop and namespace merge passed'
        }
    nested.rename(col.c.v.from(col.a.b.v), col.a.b.v.from(col.c.v))
        .project(left:col.a, right:[value:col.c.v], text:'a.b.v').rows.view { row ->
            assert row.left.b == [v:3, keep:2] && row.right.value == 1 && row.text == 'a.b.v'
            'Simultaneous rename and map projection passed'
        }
    nested.select(col.a).rows.view { row ->
        assert row.values == [a:[b:[v:1,keep:2]]]
        'Original namespace preserved'
    }
    spec.parameters('custom', defaults:[path:spec.dim.size.n]).rows.toList().view { rows ->
        assert rows.collect { row -> row.custom.path }.sort() == [2,3]
        'Workflow dimension references passed'
    }
    def original = new legacy.relation.Row([:], [x:[v:null]])
    assert original[col.x.v] == null && col.x.v == col['x']['v']
    expectInvalid('Duplicate column') { original.merge(original) }
    expectInvalid('Unknown column') { original[col.x.missing] }
    expectInvalid('Overlapping') { nested.project(col.a, col.a.b) }
    expectInvalid('Overlapping') { nested.project(col.c.v, col.c.v) }
    expectInvalid('Duplicate column') { col.x.v.put(original.values, 5) }
    expectInvalid('Unknown dimension') { spec.parameters('other') }
    expectInvalid('Duplicate choices') { new legacy.experiment.ExperimentParameters([name:'bad', dimensions:[x:[1,1]]]) }
    expectInvalid('legacy') { new legacy.experiment.ExperimentParameters([name:'bad', stages:[:], parameters:[:]]) }
}
