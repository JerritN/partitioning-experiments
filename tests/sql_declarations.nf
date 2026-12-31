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
    def db = new sql.Database()
    def col = new legacy.relation.Column()
    def seeds = legacy.relation.Relation.dimension('seed', [first:11, second:22])
    def groups = legacy.relation.Relation.dimension('size', [both:2])
    def singleton = db.table('experiment', legacy.relation.Relation.constant())
    def members = db.table('members', seeds.join(groups))
    def runs = db.table('runs', seeds)
        .references('experiment_id', singleton)
        .integer('seed', col.seed)
        .real('runtime', null, nullable:true)
        .boolean('failed', false)
        .text('label', { row -> row.key.seed })
        .json('result', [stats:[seed:col.seed], cuts:[1, 2]])
        .unique('seed')
    def ensembles = db.table('ensembles', groups).integer('n', col.size)
    members.references('run_id', runs).references('group_id', ensembles).unique('run_id', 'group_id')

    // A reduced relation can retain a parent key in its values.
    def winner = db.table('winner', legacy.relation.Relation.constant([selected:[seed:'second']]))
    expectInvalid('Explicit key required') { winner.references('run_id', runs) }
    winner.references('run_id', runs, col.selected)
    db.validate()
    assert db.tables*.name == ['experiment', 'members', 'runs', 'ensembles', 'winner']
    assert members.uniqueConstraints == [['run_id','group_id']]
    assert members.references.run_id.target.is(runs)
    assert runs.columns.failed.type.storageType == 'INTEGER'
    assert !runs.columns.seed.nullable && runs.columns.runtime.nullable

    runs.source.tuples(runs.name, runs.referenceExpressions, runs.columnExpressions).toList().view { rows ->
        assert rows.size() == 2
        rows.each { key, name, refs, fields ->
            assert name == 'runs' && refs == [experiment_id:[:]]
            assert fields.label == key.seed && fields.failed == 0 && fields.runtime == null
            assert fields.seed == (key.seed == 'first' ? 11 : 22)
            assert new groovy.json.JsonSlurper().parseText(fields.result) == [stats:[seed:fields.seed], cuts:[1,2]]
        }
        'Typed projections passed'
    }
    members.source.tuples(members.referenceExpressions).toList().view { rows ->
        assert rows.size() == 2
        rows.each { key, refs -> assert refs == [run_id:[seed:key.seed], group_id:[size:'both']] }
        'Membership projections passed'
    }
    winner.source.tuples(winner.referenceExpressions).toList().view { rows ->
        assert rows == [[[:], [run_id:[seed:'second']]]]
        'Explicit key passed'
    }

    expectInvalid('Invalid table') { db.table('sqlite_test', seeds) }
    expectInvalid('Duplicate table') { db.table('runs', seeds) }
    expectInvalid('reserved column') { runs.integer('ID', 0) }
    expectInvalid('reserved column') { runs.text('dimension_choices', '') }
    expectInvalid('reserved column') { runs.references('Seed', singleton) }
    expectInvalid('reserved column') { runs.integer('experiment_id', 0) }
    expectInvalid('Unknown keys') { runs.text('test', '', optional:true) }
    expectInvalid('Invalid nullable') { runs.text('test', '', nullable:1) }
    expectInvalid('Unknown column') { runs.unique('missing') }
    expectInvalid('Invalid unique') { runs.unique('seed', 'seed') }
    expectInvalid('Duplicate unique') { members.unique('group_id', 'run_id') }

    def bad = new legacy.relation.Row([:], [selected:[size:'both'], seed:null])
    expectInvalid('Expected key') { bad.resolve(winner.referenceExpressions) }
    expectInvalid('Missing required') { bad.resolve(runs.columnExpressions.seed) }
    expectInvalid('Expected INTEGER') { new legacy.relation.Row([:], [seed:1.5]).resolve(runs.columnExpressions.seed) }
    expectInvalid('Expected INTEGER') { new legacy.relation.Row([:], [seed:9223372036854775808G]).resolve(runs.columnExpressions.seed) }

    def other = new sql.Database()
    other.table('experiment', seeds).references('run_id', runs)
    expectInvalid('Unregistered table') { other.validate() }
    def checks = new sql.Database()
    def values = checks.table('typed', seeds)
        .real('runtime', col.runtime).boolean('flag', col.flag).json('report', col.report)
    def row = new legacy.relation.Row([:], [runtime:Double.NaN, flag:1, report:'{}'])
    expectInvalid('Expected REAL') { row.resolve(values.columnExpressions.runtime) }
    expectInvalid('Expected BOOLEAN') { row.resolve(values.columnExpressions.flag) }
    expectInvalid('Expected JSON') { row.resolve(values.columnExpressions.report) }
    expectInvalid('Missing target') { values.references('broken', null) }
    expectInvalid('Missing key') { values.references('broken', runs, null) }

    def a = checks.table('a', seeds)
    def b = checks.table('b', seeds).references('a_id', a)
    a.references('b_id', b)
    expectInvalid('Cyclic reference') { checks.validate() }
}
