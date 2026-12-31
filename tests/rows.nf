def expectInvalid(String message, Closure action) {
    try {
        action.call()
    } catch (IllegalArgumentException ex) {
        assert ex.message.contains(message)
        return
    }
    throw new AssertionError("Expected failure containing: ${message}")
}

workflow {
    def choices = relation.Choices.from([1, '1', true, false, 0.250])
    assert relation.Choices.from(choices).is(choices)
    assert choices.size() == 5 && choices.contains(1.0)
    assert choices[1L] instanceof Integer && choices['1'] == '1'
    assert choices[true] && !choices[false]
    assert choices[0.25d] == 0.250
    assert choices.values().toList() == [1, '1', true, false, 0.250]
    assert choices.labels().first() instanceof BigInteger
    assert relation.Choices.from([]).size() == 0
    def options = [n:2]
    def named = new relation.Choices([small:options, none:null])
    options.clear()
    assert named['small'].n == 2 && named['none'] == null
    expectInvalid('Unknown choice') { named['other'] }
    expectInvalid('Duplicate choice') { new relation.Choices([1, 1.0]) }
    expectInvalid('Duplicate choice') { new relation.Choices([(1):'a', (1L):'b']) }
    expectInvalid('Invalid choice') { new relation.Choices([' ']) }
    expectInvalid('Invalid choice') { new relation.Choices([null]) }
    expectInvalid('Invalid numeric') { new relation.Choices([Double.NaN]) }
    expectInvalid('Invalid numeric') { new relation.Choices([Float.POSITIVE_INFINITY]) }

    def source = [graph:'a', member:1]
    def key = new relation.DimensionKey(source)
    source.clear()
    assert relation.DimensionKey.from(key).is(key)
    assert key.dimensions == ['graph','member'].toSet()
    assert key.contains('graph') && key['member'] == 1
    def index = [(key):42]
    [1, 1L, 1.0, 1.00, 1.0d].each { value ->
        def equivalent = new relation.DimensionKey([member:value, graph:'a'])
        assert equivalent == key && equivalent.hashCode() == key.hashCode()
        assert index[equivalent] == 42
    }
    assert !index.containsKey(new relation.DimensionKey([graph:'a', member:'1']))
    assert key.select(['graph']) == key.drop(['member'])
    assert key.select([]) == new relation.DimensionKey()
    assert key.drop(['member']).extend([member:1L]) == key
    assert key.merge([member:1.0, seed:3]) == key.extend([seed:3])
    expectInvalid('Invalid dimension') { new relation.DimensionKey(['a.b':1]) }
    expectInvalid('Unknown dimension') { key['unknown'] }
    expectInvalid('Unknown dimension') { key.select(['unknown']) }
    expectInvalid('Unknown dimension') { key.drop(['unknown']) }
    expectInvalid('Duplicate dimension') { key.extend([member:1]) }
    expectInvalid('Conflicting dimension') { key.merge([member:2]) }

    def col = new relation.Column()
    def left = new relation.Row(key, [options:[seed:11], missing:null])
    def right = new relation.Row([graph:'a', size:2], new relation.Values([options:[threads:4]]))
    def row = left.merge(right)
    assert row.key == key.extend([size:2])
    assert row.values[col.options] == [seed:11, threads:4]
    assert !left.values.contains(col.options.threads)
    assert row.resolve(col.missing) == null
    assert row.resolve([fields:[col.options.seed, { r -> r.key['size'] }, false]]) == [fields:[11,2,false]]
    assert row.resolve({ r -> [col.options.seed] }) == [col.options.seed]
    expectInvalid('Duplicate column') { left.merge(left) }
    expectInvalid('Unknown column') { row.resolve(col.unknown) }
    println 'Choices, dimension keys and rows passed'
}
