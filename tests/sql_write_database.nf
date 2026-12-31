include { WRITE_DATABASE; WRITE_DATABASE as WRITE_EMPTY } from '../subworkflows/sql/write_database.nf'

workflow {
    def col = new legacy.relation.Column()
    def runs = legacy.relation.Relation.dimension('seed', [first:11, second:22])
    def groups = legacy.relation.Relation.dimension('size', [one:1, both:2])
    def members = runs.join(groups).where { row -> row.size == 2 || row.seed == 11 }

    def db = new sql.Database()
    def mapping = db.table('members', members)
    def samples = db.table('runs', runs).integer('seed', col.seed)
    def ensembles = db.table('ensembles', groups).integer('n', col.size)
    mapping.references('run_id', samples).references('ensemble_id', ensembles)
        .unique('run_id', 'ensemble_id')
    db.table('experiment', legacy.relation.Relation.constant()).text('label', "O'Brien\r\nλ")

    def empty = new sql.Database()
    empty.table('runs', runs.where { false }).integer('seed', col.seed)

    WRITE_DATABASE(db)
    WRITE_EMPTY(empty)
    CHECK_OUTPUTS(WRITE_DATABASE.out.database, WRITE_DATABASE.out.sql, WRITE_EMPTY.out.database)
}

process CHECK_OUTPUTS {
    input:
    path populated, stageAs: 'populated.sqlite'
    path scriptFile, stageAs: 'replay.sql'
    path unpopulated, stageAs: 'empty.sqlite'

    script:
    '''
    python3 - <<'PY'
    import sqlite3
    from pathlib import Path

    replay = sqlite3.connect(':memory:')
    replay.executescript(Path('replay.sql').read_bytes().decode('utf-8'))
    assert not replay.in_transaction
    for db in (sqlite3.connect('populated.sqlite'), replay):
        assert db.execute('PRAGMA foreign_key_check').fetchall() == []
        assert db.execute('SELECT label FROM experiment').fetchone() == ("O'Brien" + chr(13) + chr(10) + "λ",)
        assert db.execute("""
            SELECT n, seed FROM members
            JOIN runs ON runs.id = members.run_id
            JOIN ensembles ON ensembles.id = members.ensemble_id
            ORDER BY n, seed
        """).fetchall() == [(1, 11), (2, 11), (2, 22)]

    empty = sqlite3.connect('empty.sqlite')
    assert empty.execute('SELECT seed FROM runs').fetchall() == []
    PY
    '''
}
