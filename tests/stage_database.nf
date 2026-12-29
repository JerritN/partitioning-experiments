include { WRITE_DATABASE } from '../subworkflows/write_database.nf'

def rejects(Closure action) {
    try {
        action.call()
    } catch (AssertionError | IllegalArgumentException _expected) {
        return true
    }
    return false
}

workflow {
    def a = [revision: 'a']
    def b = [revision: 'b']
    def buildIdentity = [stage: 'compiler']
    def builds = new database.Table(name: 'builds', identity: buildIdentity).text('revision')
    def runs = new database.Table(name: 'runs')
        .references('build_id', buildIdentity, from: 'compiler')
        .references('other_id', buildIdentity)
        .integer('cut')
        .boolean('partial', nullable: true)
        .unique('build_id', 'other_id')
    assert runs.identity == 'runs'
    assert runs.createStatement().contains('REFERENCES "[stage:compiler]"(id)')

    runs.addRow('first', [compiler: a, other_id: b], [cut: 1, partial: true])
    assert rejects { runs.references('late', 'builds') }
    assert rejects { runs.addRow('second', [:], [cut: 2]) }
    assert rejects { runs.addRow('second', [compiler: b, other_id: a], [build_id: 1]) }
    runs.addRow('second', [compiler: b, other_id: a], [cut: 2])
    assert runs.idFor('second') == 2
    assert rejects { runs.addRow('first', [compiler: a, other_id: b], [:]) }
    assert rejects { runs.jsonLines().iterator().next() }

    builds.addRow(b, [:], [revision: 'b'])
    builds.addRow(a, [:], [revision: 'a'])
    assert builds.jsonLines().toList().size() == 2
    def contents = database.DatabaseBuilder.build([runs, builds])
    assert contents.schema.contains('REFERENCES "builds"(id)')
    assert new groovy.json.JsonSlurper().parseText(contents.rows.runs.iterator().next()).build_id == builds.idFor(a)

    def reports = new database.Table(name: 'reports')
        .text('label').unique('label')
        .real('runtime')
        .json('result')
    def schema = reports.createStatement()
    assert rejects { reports.integer('ID') }
    assert rejects { reports.integer('LABEL') }
    assert rejects { reports.references('Label', 'builds') }
    assert rejects { reports.text('bad', nullable: 'yes') }
    assert rejects { reports.text('bad', optional: true) }
    assert rejects { reports.unique('unknown') }
    assert rejects { reports.unique('label', 'label') }
    assert rejects { reports.unique('label') }
    def data = [label: "O'Brien", runtime: 0.25, result: [cut: 1, stats: [sizes: [2, 3]]]]
    assert rejects { reports.addRow(1, [:], [:]) }
    assert rejects { reports.addRow(1, [:], data + [runtime: null]) }
    assert rejects { reports.addRow(1, [:], data + [runtime: Double.NaN]) }
    assert rejects { reports.addRow(1, [:], data + [label: 1]) }
    assert rejects { reports.addRow(1, [:], data + [result: '{}']) }
    assert rejects { reports.addRow(1, [:], data + [unknown: 1]) }
    reports.addRow(1, [:], data)
    assert rejects { reports.integer('late') }
    assert rejects { reports.unique('runtime') }
    assert reports.createStatement() == schema

    def flags = new database.Table(name: 'flags').integer('count').boolean('flag', nullable: true)
    assert rejects { flags.addRow(1, [:], [count: 1.5]) }
    assert rejects { flags.addRow(1, [:], [count: 1, flag: 1]) }
    flags.addRow(1, [:], [count: 0, flag: false])
    flags.addRow(2, [:], [count: 1, flag: null])

    def empty = new database.Table(name: 'empty_stage')
        .references('build_id', buildIdentity)
        .real('score', nullable: true)
        .integer('iterations')
    WRITE_DATABASE(channel.value(runs).mix(channel.value(builds), channel.value(reports), channel.value(flags), empty.collectRows(channel.empty())))
    CHECK_DATABASE(WRITE_DATABASE.out.database)
}

process CHECK_DATABASE {
    input:
    path database, stageAs: 'input.sqlite'

    script:
    '''
    python3 - <<'PY'
    import json
    import sqlite3
    db = sqlite3.connect("input.sqlite")
    assert db.execute("PRAGMA foreign_key_check").fetchall() == []
    assert db.execute("SELECT COUNT(*) FROM empty_stage").fetchone() == (0,)
    columns = db.execute("PRAGMA table_info(empty_stage)").fetchall()
    assert [row[1:4] for row in columns[1:]] == [
        ('build_id', 'INTEGER', 1), ('score', 'REAL', 0), ('iterations', 'INTEGER', 1)]
    label, runtime, result = db.execute("SELECT label, runtime, result FROM reports").fetchone()
    assert label == "O'Brien" and runtime == 0.25
    assert json.loads(result) == {"cut": 1, "stats": {"sizes": [2, 3]}}
    assert db.execute("SELECT count, flag FROM flags ORDER BY id").fetchall() == [(0, 0), (1, None)]
    assert db.execute("SELECT count(*) FROM sqlite_master WHERE name='experiments'").fetchone() == (0,)
    assert db.execute("SELECT revision, partial FROM runs JOIN builds ON builds.id=runs.build_id ORDER BY revision").fetchall() == [('a', 1), ('b', None)]
    assert db.execute("SELECT COUNT(*) FROM runs WHERE other_id != build_id").fetchone() == (2,)
    db.execute("PRAGMA foreign_keys=ON")
    try:
        db.execute("UPDATE runs SET build_id=99")
    except sqlite3.IntegrityError:
        pass
    else:
        raise AssertionError("Missing foreign key")
    for sql in [
        "INSERT INTO reports(label, runtime, result) SELECT label, runtime, result FROM reports",
        "INSERT INTO runs(build_id, other_id, cut) SELECT build_id, other_id, cut FROM runs",
    ]:
        try:
            db.execute(sql)
        except sqlite3.IntegrityError as e:
            assert "UNIQUE" in str(e)
        else:
            raise AssertionError("Missing uniqueness constraint")
    PY
    '''
}
