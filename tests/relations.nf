def expectInvalid(String message, Closure action) {
    try {
        action.call()
    } catch (IllegalArgumentException ex) {
        assert ex.message.contains(message)
        return
    }
    throw new AssertionError("Expected failure containing: ${message}")
}

def expectReadOnly(Closure action) {
    try {
        action.call()
    } catch (UnsupportedOperationException expected) {
        return
    }
    throw new AssertionError('Expected a read-only collection')
}

// Operator errors are asynchronous. Run with --invalid_case NAME and expect failure.
params {
    invalid_case: String = ''
}

workflow {
    if (params.invalid_case) {
        INVALID_INPUT(params.invalid_case)
    } else {
        CHECK_RELATIONS()
    }
}

workflow INVALID_INPUT {
    take:
    scenario

    main:
    if (scenario == 'null-output') {
        relation.Relation.unit().toChannel { row -> null }.view()
    } else if (scenario == 'scalar') {
        relation.Relation.unit().toKeyedTuples { row -> 42 }.view()
    } else {
        def cases = [
            arity: [new relation.DimensionKey([seed:1]), 1, 2],
            map: [[seed:1], 42],
            dimensions: [new relation.DimensionKey([other:1]), 42]
        ]
        assert cases.containsKey(scenario)
        def input = channel.value(cases[scenario])
        relation.Relation.fromKeyedTuples(['seed'], input, 'x').toChannel { row -> row }.view()
    }
}

workflow CHECK_RELATIONS {
    def label = new groovy.util.Expando(toString: { -> throw new AssertionError('Unexpected label formatting') })
    def opaque = new relation.DimensionKey([id:label])
    relation.Relation.fromKeyedTuples(['id'], channel.of(tuple(opaque, 42)), 'n')
        .toChannel { r -> r['n'] }.toList().view { items ->
            assert items == [42]
            'Successful extraction skipped key formatting'
        }

    def key = new relation.DimensionKey([graph:'a'])
    def dims = ['graph']
    def names = 'tool,exe'.split(',')
    def builds = relation.Relation.empty(dims, ['revision'])
    def tools = builds.resultsFrom(channel.of(
        tuple(key, 'natural_cuts', 'NaturalCuts'),
        tuple(key, 'partitioner', 'MtKaHyPar')), names)
    dims.clear()
    names[0] = 'changed'
    assert builds.dimensions == ['graph'].toSet()
    assert tools.columns == ['tool','exe'].toSet()
    expectReadOnly { tools.columns.clear() }
    expectReadOnly { tools.dimensions.add('extra') }
    tools.toKeyedTuples { r -> [r['tool'], r['exe']] }.toList().view { items ->
        assert items.size() == 2 && items.every { it[0] == key }
        assert items.collectEntries { k, tool, exe -> [(tool):exe] } ==
            [natural_cuts:'NaturalCuts', partitioner:'MtKaHyPar']
        'Independent results and stable tuple mapping passed'
    }

    def empty = relation.Relation.empty(['graph'], ['tool','exe'])
    tools.mix(empty, tools).toChannel { r -> r['tool'] }.count().view { n ->
        assert n == 4
        'Mixed rows passed'
    }
    def unit = relation.Relation.unit()
    assert unit.columns.isEmpty() && unit.dimensions.isEmpty()
    def keys = unit.resultsFrom(unit.toKeyedTuples { r -> [] })
    keys.toKeyedTuples { r -> [] }.toList().view { items ->
        assert items == [[new relation.DimensionKey()]]
        'Key-only round trip passed'
    }
    def list = relation.Relation.fromChannel(channel.value([1,2]), 'list')
    list.join(unit).toChannel { r -> r['list'] }.toList().view { items ->
        assert items == [[1,2]]
        'List payload and join identity passed'
    }
    def values = relation.Relation.fromChannel(channel.of(1,2), 'x')
    def others = relation.Relation.fromChannel(channel.of(10,20), 'y')
    values.join(others).toChannel { r -> r['x'] + r['y'] }.toList().view { sums ->
        assert sums.sort() == [11,12,21,22]
        'Cartesian join passed'
    }

    def samples = relation.Relation.fromKeyedTuples(['graph','seed'], channel.of(
        tuple(new relation.DimensionKey([graph:'a', seed:1]), 10),
        tuple(new relation.DimensionKey([graph:'a', seed:2]), 20),
        tuple(new relation.DimensionKey([graph:'b', seed:3]), 30)), 'seed')
    def joined = samples.join(tools)
    assert joined.dimensions == ['graph','seed'].toSet()
    assert joined.columns == ['seed','tool','exe'].toSet()
    joined.toChannel { r -> r.key['seed'] }.toList().view { seeds ->
        assert seeds.sort() == [1,1,2,2]
        'Many-to-many join passed'
    }
    def variants = relation.Relation.fromKeyedTuples(['graph','variant'], channel.of(
        tuple(new relation.DimensionKey([graph:'a', variant:1]))))
    samples.join(variants).toChannel { r -> [r.key['seed'], r.key['variant']] }.toList().view { pairs ->
        assert pairs.sort { it[0] } == [[1,1],[2,1]]
        'Partial dimension overlap passed'
    }
    def output = samples.toKeyedTuples { r -> [[r['seed'], null], null] }
    def result = relation.Relation.fromKeyedTuples(['seed','graph'], output, 'nested', 'optional')
    samples.joinExact(result).where { r -> r.key['seed'] > 1 }
        .toChannel { r -> [r['seed'], r['nested'], r['optional']] }.toList().view { items ->
            assert items.sort { it[0] } == [[20,[20,null],null], [30,[30,null],null]]
            'Exact join and nested tuple round trip passed'
        }
    expectInvalid('Duplicate dimension') { relation.Relation.empty(['x','x'], []) }
    expectInvalid('Invalid dimension') { relation.Relation.empty(['a.b'], []) }
    expectInvalid('Duplicate column') { unit.resultsFrom(channel.empty(), 'x', 'x') }
    expectInvalid('Invalid column') { relation.Relation.fromChannel(channel.empty(), 'a.b') }
    expectInvalid('identical dimensions') { samples.joinExact(tools) }
    expectInvalid('identical dimensions') { tools.mix(values) }
    expectInvalid('identical columns') { values.mix(others) }
    expectInvalid('Overlapping columns') { empty.join(empty) }
    expectInvalid('Overlapping columns') { empty.joinExact(empty) }
}
