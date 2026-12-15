package database

import relation.Relation
import util.SqlPlotResult

/** Link keyed metadata to other tables by their dimension labels. */
class RelationTable {
    final String name
    final Set dimensions
    private final def metadata
    private final Map parents = [:]

    RelationTable(String name, Relation inputs, metadata) {
        this.name = name
        this.dimensions = inputs.dimensions
        this.metadata = metadata
    }

    RelationTable references(String column, RelationTable parent) {
        assert !parents.containsKey(column) : "Duplicate reference: ${name}.${column}"
        assert dimensions.containsAll(parent.dimensions) : "Missing dimensions for ${name}.${column}"
        parents[column] = parent
        this
    }

    def collectRows() {
        def table = new Table(name: name)
        parents.each { column, parent -> table.references(column, parent.name) }
        table.collectRows(metadata.map { key, fields ->
            assert key.keySet() == dimensions : "Unexpected dimensions for ${name}: ${key}"
            def keys = parents.collectEntries { column, parent -> [(column): key.subMap(parent.dimensions)] }
            [key, keys, SqlPlotResult.mergeFields(fields, [dimension_choices: SqlPlotResult.sortedJson(key)])]
        })
    }
}
