/**
 * Loads a generated schema and its JSON Lines tables into SQLite.  
 *
 * **Inputs**  
 * `schema`: SQL table definitions.  
 * `tables`: One <table>.jsonl file per declared table.  
 *
 * **Outputs**  
 * `database`: The populated database after foreign-key validation.  
 */
process LOAD_SQLITE_DATABASE {
    input:
    path schema, stageAs: 'schema.sql'
    path tables, stageAs: 'tables/*', arity: '1..*'

    output:
    path 'database.sqlite', emit: database

    script:
    template 'load_sqlite_database.py'
}
