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
    def source = [graph:'a', member:1]
    def key = new relation.DimensionKey(source)
    source.clear()
    assert relation.DimensionKey.from(key).is(key)
    assert key.dimensions == ['graph','member'].toSet()
    assert key.contains('graph') && key['member'] == 1
    def reordered = new relation.DimensionKey([member:1, graph:'a'])
    assert reordered == key && reordered.hashCode() == key.hashCode()
    def index = [(key):42]
    assert index[reordered] == 42
    [1L, 1.0, 1.0d, '1'].each { value ->
        def other = new relation.DimensionKey([graph:'a', member:value])
        assert other != key && !index.containsKey(other)
        expectInvalid('Conflicting dimension') { key.merge(other) }
    }

    def decimal = new relation.DimensionKey([fraction:1.0])
    def scaled = new relation.DimensionKey([fraction:1.00])
    assert decimal['fraction'] instanceof BigDecimal
    assert decimal != scaled && [(decimal):1, (scaled):2].size() == 2
    expectInvalid('Conflicting dimension') { decimal.merge(scaled) }

    def nullable = new relation.DimensionKey([optional:null])
    assert nullable.contains('optional') && nullable['optional'] == null
    assert nullable != new relation.DimensionKey()
    assert nullable.merge([optional:null]) == nullable
    expectInvalid('Conflicting dimension') { nullable.merge([optional:1]) }
    def label = [region:'a', seeds:[1, 2]]
    assert key.extend([custom:label])['custom'].is(label)

    assert key.select(['graph']) == key.drop(['member'])
    assert key.select([]) == new relation.DimensionKey()
    assert key.drop(['member']).extend([member:1]) == key
    assert key.merge([member:1, seed:3]) == key.extend([seed:3])
    expectInvalid('Invalid dimension') { new relation.DimensionKey(['a.b':1]) }
    expectInvalid('Unknown dimension') { key['unknown'] }
    expectInvalid('Unknown dimension') { key.select(['unknown']) }
    expectInvalid('Unknown dimension') { key.drop(['unknown']) }
    expectInvalid('Duplicate dimension') { key.extend([member:1]) }
    expectInvalid('Conflicting dimension') { key.merge([member:2]) }

    def options = [seed:11]
    def left = relation.Relation.fromKeyedTuples(['graph','member'],
        channel.of(tuple(key, options, null)), 'options', 'missing')
    def right = relation.Relation.fromKeyedTuples(['graph','size'],
        channel.of(tuple(new relation.DimensionKey([graph:'a', size:2]), 4)), 'threads')

    left.join(right).toChannel { row -> row }.toList().view { rows ->
        assert rows.size() == 1
        def row = rows.first()
        assert row.key == key.extend([size:2])
        assert row['options'].is(options) && row['options'].seed == 11
        assert row['threads'] == 4 && row['missing'] == null
        expectInvalid('Unknown column') { row['unknown'] }
        'Dimension keys and rows passed'
    }
    left.toChannel { row -> row }.view { row ->
        assert row.key == key && row['options'].is(options)
        expectInvalid('Unknown column') { row['threads'] }
        'Left row preserved'
    }
    right.toChannel { row -> row }.view { row ->
        assert row.key.dimensions == ['graph','size'].toSet()
        expectInvalid('Unknown column') { row['options'] }
        'Right row preserved'
    }
}
