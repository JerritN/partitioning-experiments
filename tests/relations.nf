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
    def col = new relation.Column()
    def left = relation.Relation.fromChannel(['graph', 'seed'], channel.of(1,2,3)) { n ->
        new relation.Row([graph:n == 3 ? 'b' : 'a', seed:n], [n:n])
    }
    def right = relation.Relation.fromTuples(['graph'], channel.of(
        tuple([graph:'a'], 10), tuple([graph:'a'], 20), tuple([graph:'c'], 30)), col.run.id)
    def joined = left.join(right)
    assert joined.dimensions == ['graph','seed'].toSet()
    joined.extract { row -> row.values[col.n] + row.values[col.run.id] }.toList().view { sums ->
        assert sums.sort() == [11,12,21,22]
        'Many-to-many join passed'
    }
    def groups = joined.groupBy(['bucket'], { row -> [bucket:row.values[col.n]] }) { key, members ->
        new relation.Values([total:members.sum { it.values[col.run.id] }, bucket:key['bucket']])
    }
    groups.tuples(col.total, col.bucket).toList().view { items ->
        assert items.size() == 2
        items.each { key, total, bucket -> assert total == 30 && bucket == key['bucket'] }
        'Grouping passed'
    }
    def inputs = relation.Relation.fromValues(channel.of([x:1], [x:2]))
    def outputs = relation.Relation.fromValues(channel.of(10,20)) { n -> [x:n] }
    inputs.join(outputs) { a, b -> [sum:a.values[col.x] + b.values[col.x]] }
        .extract(col.sum).toList().view { sums ->
            assert sums.sort() == [11,12,21,22]
            'Cartesian join passed'
        }
    def result = relation.Relation.fromTuples(['seed','graph'], left.tuples(col.n, [col.n,null]), col.y, col.z)
    left.joinExact(result).where { row -> row.values[col.n] > 1 }
        .extract([n:col.n,y:col.y,z:col.z]).toList().view { items ->
            assert items.sort { it.n } == [[n:2,y:2,z:[2,null]], [n:3,y:3,z:[3,null]]]
            'Tuple round trip and exact join passed'
        }
    def repeated = left.mapRows([]) { row -> new relation.Row([:],row.values) }
        .flatMapRows { row -> row.values[col.n] == 1 ? [] : [row,row] }
    repeated.mix(inputs, relation.Relation.constant()).rows.count().view { n ->
        assert n == 7
        'Mixed rows passed'
    }
    def sizes = relation.Relation.fromValues(channel.value([n:2]))
    sizes.groupBy([], { [:] }, { key, members -> [count:members.size()] })
        .extract(col.count).toList().view { counts ->
            assert counts == [1]
            'Value channel and dimensionless grouping passed'
        }
    def experiments = right.mapRows(['graph','run']) { row ->
        new relation.Row(row.key.extend([run:row.values[col.run.id]]), row.values)
    }
    def combinations = left.join(experiments)
    assert combinations.dimensions == ['graph','run','seed'].toSet()
    combinations.extract { row -> [row.key['seed'],row.key['run']] }.toList().view { pairs ->
        assert pairs.sort { a, b -> (a[0] <=> b[0]) ?: (a[1] <=> b[1]) } == [[1,10],[1,20],[2,10],[2,20]]
        'Partially overlapping dimensions passed'
    }
    def singleton = relation.Relation.constant([seed:1])
    def copy = relation.Relation.fromChannel([], singleton.rows).mapRows { it }
        .flatMapRows(['seed']) { row -> [new relation.Row([seed:row.values[col.seed]], row.values)] }
    copy.join(relation.Relation.constant()).tuples().toList().view { items ->
        assert items.size() == 1 && items.first().size() == 1 && items.first()[0]['seed'] == 1
        'Key-only tuples passed'
    }
    relation.Relation.empty(['x']).groupBy([], { [:] }, { k, rows -> [:] }).rows.count().view { n ->
        assert n == 0
        'Empty grouping passed'
    }
    expectInvalid('Duplicate dimension') { relation.Relation.empty(['x','x']) }
    expectInvalid('Invalid dimension') { relation.Relation.empty(['a.b']) }
    expectInvalid('identical dimensions') { left.mix(right) }
    expectInvalid('identical dimensions') { left.joinExact(right) }
    expectInvalid('Overlapping columns') { relation.Relation.fromTuples([],channel.empty(),col.x,col.x.y) }
}
