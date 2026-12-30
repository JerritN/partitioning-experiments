/** Execute a generated SQL transaction and expose only a committed database. */
process CREATE_SQLITE {
    input:
    path scriptFile, stageAs: 'database.sql'

    output:
    path 'database.sqlite', emit: database

    script:
    '''
    python3 - <<'PY'
    import sqlite3
    from pathlib import Path

    pending = Path('pending.sqlite')
    db = sqlite3.connect(pending)
    try:
        # Preserve line endings inside quoted SQL text.
        db.executescript(Path('database.sql').read_bytes().decode('utf-8'))
        if db.in_transaction:
            raise RuntimeError('Uncommitted database transaction')
    finally:
        db.close()
    pending.replace('database.sqlite')
    PY
    '''
}
