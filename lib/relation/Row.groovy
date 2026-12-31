package relation

import util.CollectionUtils

/** A row's dimension identity is independent of its payload. */
final class Row {
    final DimensionKey key
    final Values values

    Row(Object key, Object values) {
        this.key = DimensionKey.from(key)
        this.values = Values.from(values)
    }

    Row merge(Row other) {
        new Row(key.merge(other.key), values.extend(other.values))
    }

    /** Evaluate expressions in the original tree once, leaving resolved data untouched. */
    Object resolve(Object expression) {
        CollectionUtils.mapLeaves(expression) { leaf ->
            if (leaf instanceof Column) return values[leaf]
            if (leaf instanceof Closure) return leaf.call(this)
            leaf
        }
    }
}
