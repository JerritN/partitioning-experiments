package database

import relation.Relation
import util.SqlPlotResult

/** Link keyed metadata to other tables by their dimension labels. */
class RelationTable {
    final String name
    final Set dimensions
    private final Relation inputs
    private def metadata
    private final Map parents = [:]

    RelationTable(String name, Relation inputs, metadata = null) {
        this.name = name
        this.inputs = inputs
        this.dimensions = inputs.dimensions
        this.metadata = metadata
    }

    /** Project scalar fields from each input row instead of supplying a metadata channel. */
    RelationTable fields(Map expressions) {
        assert metadata == null : "Metadata already supplied for ${name}"
        metadata = inputs.tuples(expressions)
        this
    }

    RelationTable references(String column, RelationTable parent) {
        assert !parents.containsKey(column) : "Duplicate reference: ${name}.${column}"
        assert dimensions.containsAll(parent.dimensions) : "Missing dimensions for ${name}.${column}"
        parents[column] = parent
        this
    }

    def collectRows() {
        def table = new Table(name: name, inferColumns: true)
        parents.each { column, parent -> table.references(column, parent.name) }
        def records = metadata == null ? inputs.tuples([:]) : metadata
        table.collectRows(records.map { key, fields ->
            assert key.keySet() == dimensions : "Unexpected dimensions for ${name}: ${key}"
            def keys = parents.collectEntries { column, parent -> [(column): key.subMap(parent.dimensions)] }
            [key, keys, SqlPlotResult.mergeFields(fields, [dimension_choices: SqlPlotResult.sortedJson(key)])]
        })
    }
}
