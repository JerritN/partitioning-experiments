def expectInvalid(message, Closure action) {
    try {
        action.call()
    } catch (IllegalArgumentException ex) {
        assert ex.message.contains(message)
        return
    }
    throw new AssertionError("Expected failure containing: ${message}")
}

process CHECK_SQL {
    input:
    path scriptFile, stageAs: 'database.sql'

    script:
    '''
    python3 - <<'PY'
    import json
    import sqlite3
    from pathlib import Path

    db = sqlite3.connect(':memory:')
    db.executescript(Path('database.sql').read_bytes().decode('utf-8'))
    assert not db.in_transaction
    assert db.execute('PRAGMA foreign_keys').fetchone() == (1,)
    assert db.execute('PRAGMA foreign_key_check').fetchall() == []
    assert db.execute('SELECT * FROM empty_table').fetchall() == []

    rows = db.execute("""
        SELECT r.dimension_choices, r."select", r.runtime, r.failed, r.note, r.report,
               p.dimension_choices
        FROM runs r JOIN "group" p ON r.group_id = p.id ORDER BY r."select"
    """).fetchall()
    assert len(rows) == 2
    for row, label, seed in zip(rows, ['first', 'second'], [11, 22]):
        choices, number, runtime, failed, note, report, parent = row
        assert json.loads(choices) == {'seed': label}
        assert number == seed and runtime == 0.125 and failed == 0 and note is None
        assert json.loads(report) == {'stats': {'seed': seed}}
        assert json.loads(parent) == {}
    assert db.execute('SELECT label FROM "group"').fetchone() == ("O'Brien; -- λ" + chr(10) + "line",)

    # Each statement violates one independent constraint.
    for statement in [
        'UPDATE runs SET "select" = 11 WHERE "select" = 22',
        'UPDATE runs SET group_id = 99',
        'UPDATE runs SET failed = NULL',
    ]:
        try:
            db.execute(statement)
        except sqlite3.IntegrityError:
            db.rollback()
        else:
            raise AssertionError(statement)
    PY
    '''
}

workflow {
    def db = new sql.Database()
    def col = new legacy.relation.Column()
    def seeds = legacy.relation.Relation.dimension('seed', [first:11, second:22])
    def runs = db.table('runs', seeds)
    def group = db.table('group', legacy.relation.Relation.constant()).text('label', "O'Brien; -- λ\nline")
    runs.references('group_id', group)
        .integer('select', col.seed)
        .real('runtime', 0.125)
        .boolean('failed', false)
        .text('note', null, nullable:true)
        .json('report', [stats:[seed:col.seed]])
        .unique('group_id', 'select')
    db.table('empty_table', seeds.where { false })

    def invalid = new sql.SqlGenerator(db)
    expectInvalid('Unknown table') { invalid.insert([:], 'missing', [:], [:]) }
    expectInvalid('Unexpected references') { invalid.insert([:], 'runs', [:], [:]) }
    expectInvalid('Unexpected columns') { invalid.insert([:], 'group', [:], [:]) }
    expectInvalid('NUL') { invalid.insert([:], 'group', [:], [label:'a\u0000b']) }

    def incomplete = new sql.SqlGenerator(db)
    def row = new legacy.relation.Row([seed:'first'], [seed:11])
    incomplete.insert(row.key, runs.name, row.resolve(runs.referenceExpressions), row.resolve(runs.columnExpressions))
    expectInvalid('Undefined row in group') { incomplete.finish() }

    // Force child-first arrival, including schema creation in child-first order.
    def generator = new sql.SqlGenerator(db)
    def records = db.tables.inject(channel.empty()) { stream, table ->
        stream.concat(table.source.tuples(table.name, table.referenceExpressions, table.columnExpressions))
    }
    def scriptFile = records.map { key, name, refs, fields ->
        generator.insert(key, name, refs, fields)
    }.toList().map { inserts ->
        ([generator.header] + inserts + generator.finish()).join('\n')
    }.collectFile(name: 'database.sql')
    CHECK_SQL(scriptFile)
}
