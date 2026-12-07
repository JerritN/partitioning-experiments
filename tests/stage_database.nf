include { LOAD_SQLITE_DATABASE } from '../modules/load_sqlite_database.nf'

def rejects(Closure action) {
    try {
        action.call()
    } catch (AssertionError expected) {
        return true
    }
    return false
}

workflow {
    def a = [revision: 'a']
    def b = [revision: 'b']
    def buildIdentity = [stage: 'compiler']
    def builds = new database.Table(name: 'builds', identity: buildIdentity)
    def runs = new database.Table(name: 'runs')
        .references('build_id', buildIdentity)
        .references('other_id', buildIdentity)
    assert runs.identity == 'runs'
    assert runs.createStatement().contains('REFERENCES "[stage:compiler]"(id)')

    runs.addRow('first', [build_id: a, other_id: b], [cut: 1, partial: true])
    assert rejects { runs.references('late', 'builds') }
    assert rejects { runs.addRow('second', [:], [cut: 2]) }
    assert rejects { runs.addRow('second', [build_id: b, other_id: a], [build_id: 1]) }
    runs.addRow('second', [build_id: b, other_id: a], [cut: 2])
    assert runs.idFor('second') == 2
    assert rejects { runs.addRow('first', [build_id: a, other_id: b], [:]) }
    assert rejects { runs.jsonLines().iterator().next() }

    builds.addRow(b, [:], [revision: 'b'])
    builds.addRow(a, [:], [revision: 'a'])
    assert builds.jsonLines().toList().size() == 2
    def contents = database.DatabaseBuilder.build([runs, builds])
    assert contents.schema.contains('REFERENCES "builds"(id)')
    assert new groovy.json.JsonSlurper().parseText(contents.rows.runs.iterator().next()).build_id == builds.idFor(a)

    def empty = new database.Table(name: 'empty_stage').references('build_id', buildIdentity)
    def prepared = database.TableChannels.files([channel.value(runs), channel.value(builds),
        database.TableChannels.collectRows(empty, channel.empty())])
    LOAD_SQLITE_DATABASE(prepared.schema, prepared.tables)
    CHECK_DATABASE(LOAD_SQLITE_DATABASE.out.database)
}

process CHECK_DATABASE {
    input:
    path database, stageAs: 'input.sqlite'

    script:
    '''
    python3 - <<'PY'
    import sqlite3
    db = sqlite3.connect("input.sqlite")
    assert db.execute("PRAGMA foreign_key_check").fetchall() == []
    assert db.execute("SELECT COUNT(*) FROM empty_stage").fetchone() == (0,)
    assert db.execute("SELECT name FROM pragma_table_info('empty_stage')").fetchall() == [('id',), ('build_id',)]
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
    PY
    '''
}
