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
    def graphs = legacy.relation.Relation.dimension('graph', [a:'a.graph'])
    def seeds = legacy.relation.Relation.dimension('seed', [first:11, second:22])
    def runs = db.table('runs', graphs.join(seeds))
    def index = new sql.TableIndex(runs)
    index.validate()

    expectInvalid('Invalid key for runs') { index.idFor(null) }
    expectInvalid('Invalid key for runs') { index.define([graph:'a']) }
    expectInvalid('Invalid key for runs') { index.idFor([graph:'a', seed:'first', extra:1]) }
    expectInvalid('Invalid key for runs') { index.define([graph:'a', other:'first']) }

    // References can precede definitions. Key iteration order is irrelevant.
    def key = [graph:'a', seed:'first']
    def first = index.idFor(key)
    key.seed = 'second'
    def second = index.define(key)
    assert first == 1L && second == 2L
    assert index.idFor([seed:'first', graph:'a']) == first
    assert index.idFor(key) == second
    assert index.define([seed:'first', graph:'a']) == first
    expectInvalid('Duplicate row in runs') { index.define(key) }
    index.validate()

    def independent = new sql.TableIndex(runs)
    assert independent.idFor(key) == 1L
    expectInvalid('Undefined row in runs') { independent.validate() }

    def singleton = new sql.TableIndex(db.table('experiment', legacy.relation.Relation.constant()))
    assert singleton.idFor([:]) == 1L
    expectInvalid('Undefined row in experiment') { singleton.validate() }
    assert singleton.define([:]) == 1L
    expectInvalid('Duplicate row in experiment') { singleton.define([:]) }
    singleton.validate()

    // Feed both children before their shared parent through real projections.
    def inputs = db.table('inputs', graphs)
    runs.references('input_id', inputs)
    db.validate()
    def parents = new sql.TableIndex(inputs)
    def children = runs.source.tuples(runs.name, runs.referenceExpressions)
    def definitions = inputs.source.tuples(inputs.name, inputs.referenceExpressions)
    children.concat(definitions).map { rowKey, name, refs ->
        name == 'runs' ? parents.idFor(refs.input_id) : parents.define(rowKey)
    }.toList().view { ids ->
        assert ids == [1L, 1L, 1L]
        parents.validate()
        'Table index checks passed'
    }
}
