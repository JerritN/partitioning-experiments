package database

import groovy.json.JsonOutput
import nextflow.Channel
import util.SqlPlotResult

/** Materialize stage facts and their plan-defined relationships for one experiment. */
class ExperimentDatabase {
    private final Map experiment
    private final Map stages = [:]

    ExperimentDatabase(Map experiment) {
        this.experiment = experiment
    }

    void stage(String table, plan, rows, Map links = [:], Map columns = [:]) {
        assert table ==~ /[a-z][a-z0-9_]*/ && table != 'experiments' : "Invalid stage table: ${table}"
        assert !stages.containsKey(plan.id) && !stages.values().any { it.table == table } : "Duplicate stage or table: ${table}"
        assert links.keySet() == plan.producers.keySet() : "Expect one link per dependency of ${plan.id}"
        stages[plan.id] = [table: table, plan: plan, rows: rows, links: links, columns: columns,
            ids: plan.runs.withIndex().collectEntries { run, index -> [(run.key): index + 1] }]
    }

    Map compile() {
        def tables = [materialize('experiments', Channel.of(SqlPlotResult.mergeFields([id: 1], experiment)),
            [id: 'INTEGER PRIMARY KEY'], [:])]
        stages.values().each { stage ->
            def fixed = [id: 'INTEGER PRIMARY KEY', experiment_id: 'INTEGER NOT NULL REFERENCES experiments(id)',
                dimension_choices: 'TEXT NOT NULL']
            stage.links.each { role, column ->
                def producer = stages[stage.plan.producers[role]]
                assert producer != null : "Unregistered dependency at ${stage.table}.${role}"
                fixed = SqlPlotResult.mergeFields(fixed, [(column): "INTEGER NOT NULL REFERENCES ${quote(producer.table)}(id)"])
            }
            def links = Channel.fromList(stage.plan.runs).map { run ->
                def row = [id: stage.ids[run.key], experiment_id: 1, dimension_choices: SqlPlotResult.sortedJson(run.choices)]
                stage.links.each { role, column ->
                    row[column] = stages[stage.plan.producers[role]].ids[run.dependencies[role]]
                }
                [run.key, row]
            }
            def rows = links.join(stage.rows, failOnMismatch: true, failOnDuplicate: true).map { key, row, fields ->
                SqlPlotResult.mergeFields(row, fields)
            }
            tables << materialize(stage.table, rows, fixed, stage.columns)
        }
        def ddl = tables.collect { it.ddl }
        def files = tables.collect { it.file }
        def statements = ddl.size() == 1 ? ddl.first() : ddl.first().mix(*ddl.tail())
        def data = files.size() == 1 ? files.first() : files.first().mix(*files.tail())
        [schema: statements.collectFile(name: 'schema.sql', sort: true, newLine: true), tables: data.toList()]
    }

    private static String quote(String name) {
        assert name && !name.contains('\u0000') : 'Expected a nonempty SQLite identifier'
        '"' + name.replace('"', '""') + '"'
    }

    private static String affinity(value) {
        if (value == null) return ''
        if (value instanceof Boolean || value instanceof Integer || value instanceof Long) return 'INTEGER'
        if (value instanceof Number) return 'REAL'
        if (value instanceof CharSequence) return 'TEXT'
        throw new IllegalArgumentException("Expected a scalar database field, got ${value.class.simpleName}")
    }

    private static Map materialize(String name, rows, Map fixed, Map columns) {
        assert columns.values().every { it in ['TEXT','INTEGER','REAL','BLOB'] } : "Invalid column type in ${name}"
        def declared = SqlPlotResult.mergeFields(fixed, columns)
        // The empty seed also creates the JSONL file and DDL for an empty stage.
        def allRows = Channel.of([:]).concat(rows)
        def file = allRows.map { row -> row ? JsonOutput.toJson(row) + '\n' : '' }
            .collectFile(name: "${name}.jsonl", sort: false)
        def ddl = allRows.reduce([:]) { observed, row ->
            row.each { column, value ->
                def type = affinity(value)
                if (columns.containsKey(column) && type && columns[column] != type &&
                    !(columns[column] == 'REAL' && type == 'INTEGER')) {
                    throw new IllegalArgumentException("Expected ${columns[column]} for ${name}.${column}, got ${type}")
                }
                if (!declared.containsKey(column)) {
                    def previous = observed[column] ?: ''
                    observed[column] = ['TEXT', 'REAL', 'INTEGER'].find { it == previous || it == type } ?: ''
                }
            }
            observed
        }.map { observed ->
            def fields = SqlPlotResult.mergeFields(declared, new TreeMap(observed))
            assert fields.keySet().collect { it.toLowerCase(Locale.ROOT) }.unique().size() == fields.size() :
                "Case-insensitive column collision in ${name}"
            def definitions = fields.collect { column, type -> "${quote(column)} ${type ?: 'BLOB'}" }
            "CREATE TABLE ${quote(name)} (${definitions.join(', ')});"
        }
        [file: file, ddl: ddl]
    }
}
