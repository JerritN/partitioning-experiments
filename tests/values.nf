def expectInvalid(String message, Closure action) {
    try {
        action.call()
    } catch (IllegalArgumentException ex) {
        assert ex.message.contains(message)
        return
    }
    throw new AssertionError("Expected failure containing: ${message}")
}

def expectImmutable(Closure action) {
    try {
        action.call()
    } catch (UnsupportedOperationException ex) {
        return
    }
    throw new AssertionError('Expected immutable collection')
}

workflow {
    def col = new relation.Column()
    def path = ['options', 'seed']
    def seed = new relation.Column(path)
    path.clear()
    assert seed == col.options['seed']
    assert seed.hashCode() == col.options.seed.hashCode()
    assert seed.toString() == 'options.seed'
    assert col.options.contains(seed) && seed.contains(seed) && !seed.contains(col.options)
    assert col['segments'].segments == ['segments']
    expectImmutable { seed.segments.add('other') }
    expectInvalid('Empty column') { col[' '] }

    def source = [options:[seed:null, flags:[1, [x:2]]], graph:[path:'a']]
    def values = new relation.Values(source)
    source.options.flags[1].x = 3
    source.graph.clear()
    assert values[col.options.flags] == [1, [x:2]]
    assert values[col.graph.path] == 'a'
    assert values.contains(seed) && values[seed] == null
    assert !values.contains(col.options.missing) && !values.contains(col.options.seed.x)
    expectInvalid('Unknown column') { values[col.options.missing] }
    expectImmutable { values.asMap().clear() }
    expectImmutable { values[col.options.flags].add(3) }
    expectImmutable { values[col.options.flags][1].clear() }

    def added = values.insert(col.options.threads, 4)
    assert added[col.graph].is(values[col.graph])
    assert !values.contains(col.options.threads)
    assert added.drop(seed, col.options.flags)[col.options] == [threads:4]
    assert values.drop(seed, col.options.flags).asMap() == [graph:[path:'a']]
    expectInvalid('Duplicate column') { values.insert(seed, 1) }
    expectInvalid('Cannot descend') { values.insert(col.options.seed.x, 1) }
    expectInvalid('non-empty') { values.insert(col, 1) }
    expectInvalid('Unknown column') { values.drop(col.missing) }
    expectInvalid('Overlapping') { values.drop(col.options, seed) }
    expectInvalid('Overlapping') { values.drop(seed, seed) }

    def patch = new relation.Values([options:[seed:7, flags:[], threads:4]])
    assert values.defaults(patch)[col.options] == [seed:null, flags:[1,[x:2]], threads:4]
    assert values.overwrite(patch.asMap())[col.options] == patch[col.options]
    assert patch.overwrite(values)[seed] == null
    assert values.extend([options:[threads:4]]).asMap() == added.asMap()
    expectInvalid('Duplicate column: options.seed') { values.extend([options:[seed:null]]) }
    expectInvalid('Duplicate column: options') { values.extend([options:1]) }
    expectInvalid('Duplicate column: options.flags') { values.extend([options:[flags:[]]]) }
    assert relation.Values.from(values).is(values)

    def template = new relation.Values([group:patch, nested:[patch], other:null])
    assert template[col.group] == patch.asMap()
    assert template[col.nested] == [patch.asMap()]
    def leaves = []
    template.eachLeaf { leaf -> leaves.add(leaf) }
    assert leaves == [7, 4, 7, 4, null]
    def mapped = template.mapLeaves { leaf -> [original:leaf] }
    assert mapped[col.group.options.seed.original] == 7
    assert mapped[col.other] == [original:null]
    assert mapped[col.nested][0].options.flags == []
    assert template[col.other] == null
    def expression = { throw new AssertionError('Executed a closure during traversal') }
    def expressions = new relation.Values([fields:[col.seed, expression], empty:[:]])
    def visited = []
    expressions.eachLeaf { leaf -> visited.add(leaf) }
    assert visited == [col.seed, expression]
    def resolved = expressions.mapLeaves { leaf -> [leaf] }
    assert resolved[col.fields] == [[col.seed], [expression]]
    expectImmutable { resolved[col.fields][0].clear() }

    def inserted = new relation.Values().insert(col.config.options, patch)
    assert inserted[col.config.options] == patch.asMap()
    assert inserted.drop(col.config.options).asMap() == [:]
    assert values.overwrite([options:null])[col.options] == null
    assert values.defaults([options:[seed:1]])[seed] == null
    println 'Column, values and traversal checks passed'
}
