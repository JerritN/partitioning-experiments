/**
 * Writes named tables of JSON Lines records to a SQLite database.  
 *
 * **Inputs**  
 * `tables`: One or more nonempty files named <table>.jsonl, with a JSON object per line.  
 * Use scalar JSON values for columns. Missing values become SQL NULL.  
 * Python 3 with sqlite3 must be available on PATH.  
 *
 * **Outputs**  
 * `database`: SQLite database with one table per input file.  
 */
process WRITE_SQLITE_DATABASE {
    input:
    path tables, stageAs: 'tables/*', arity: '1..*'

    output:
    path 'database.sqlite', emit: database

    script:
    template 'write_sqlite_database.py'
}
