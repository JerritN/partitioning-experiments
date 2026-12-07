include { LOAD_SQLITE_DATABASE } from '../modules/load_sqlite_database.nf'

workflow {
    def a = [revision: 'a']
    def b = [revision: 'b']
    def builds = channel.of(tuple(b, [revision: 'b']), tuple(a, [revision: 'a']))
    def rows = channel.of(tuple('first', [build_id: a, other_id: b, cut: 1, partial: true]),
        tuple('second', [build_id: b, other_id: a, cut: 2]))
    def runsTable = database.TableBuilder.build('runs', rows, [build_id: 'builds', other_id: 'builds'])
    def buildsTable = database.TableBuilder.build('builds', builds)
    def emptyTable = database.TableBuilder.build('empty_stage', channel.empty(), [build_id: 'builds'])
    buildsTable.view { table ->
        assert table instanceof database.Table
        assert table.index == [(b): 1, (a): 2]
        assert table.writeRows([:]).size() == 2
        'Prepared build table checked'
    }
    def prepared = database.DatabaseBuilder.build([runsTable, buildsTable, emptyTable])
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
