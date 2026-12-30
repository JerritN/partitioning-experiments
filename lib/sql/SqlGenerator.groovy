package sql

import groovy.json.JsonOutput
import static util.Assertions.*

/**
 * One generator per database write. Consume projected rows serially in any
 * table order, then append finish() after the last row. No row data is kept.
 */
class SqlGenerator {
    final String header
    private final Map<String, TableIndex> indexes = [:]
    private final Map<String, Map> targets = [:]
    private final Map<String, Set> columns = [:]

    SqlGenerator(Database database) {
        database.validate()
        header = Sql.header(database.tables)
        database.tables.each { table ->
            indexes[table.name] = new TableIndex(table)
            targets[table.name] = table.references.collectEntries { column, ref ->
                [(column): ref.target.name]
            }
            columns[table.name] = table.columns.keySet().toSet()
        }
    }

    /** Accept the tuple from source.tuples(name, referenceExpressions, columnExpressions). */
    String insert(Map key, String name, Map parents, Map fields) {
        assertThat(indexes.containsKey(name), "Unknown table: ${name}")
        def references = targets[name]
        assertThat(parents.keySet() == references.keySet(), "Unexpected references for ${name}: ${parents.keySet()}")
        assertThat(fields.keySet() == columns[name], "Unexpected columns for ${name}: ${fields.keySet()}")

        def row = [id: indexes[name].define(key), dimension_choices: JsonOutput.toJson(key)]
        references.each { column, target ->
            row[column] = indexes[target].idFor(parents[column])
        }
        row.putAll(fields)
        Sql.insert(name, row)
    }

    /** Deferred foreign keys allow children to be written before their parents. */
    String finish() {
        indexes.values().each { it.validate() }
        'COMMIT;'
    }
}
