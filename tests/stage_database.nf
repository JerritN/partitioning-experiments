include { LOAD_SQLITE_DATABASE } from '../modules/load_sqlite_database.nf'

workflow {
    def experiment = new experiment.dag.ExperimentBuilder('schema')
    experiment.dimension('revision', ['a', 'b'])
    experiment.stage('build', [revision: experiment.ref('revision')])
    experiment.stage('run')
    experiment.bind('run', executable: 'build')
    def plan = experiment.compile()
    def db = new database.ExperimentDatabase([name: 'schema'])
    def builds = channel.fromList(plan.build.runs).map { run -> tuple(run.key, [revision: run.inputs.revision]) }
    def rows = channel.fromList(plan.run.runs).map { run ->
        tuple(run.key, run.choices.revision == 'a' ? [cut: 1, partial: true] : [cut: 2])
    }
    db.stage('runs', plan.run, rows, [executable: 'build_id'], [cut: 'INTEGER'])
    db.stage('builds', plan.build, builds)
    def empty = new experiment.dag.StagePlan('empty', [], [:], [])
    db.stage('empty_stage', empty, channel.empty(), [:], [score: 'REAL'])
    def prepared = db.compile()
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
    assert db.execute("SELECT type FROM pragma_table_info('empty_stage') WHERE name='score'").fetchone() == ('REAL',)
    assert db.execute("SELECT revision, partial FROM runs JOIN builds ON builds.id=runs.build_id ORDER BY revision").fetchall() == [('a', 1), ('b', None)]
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
