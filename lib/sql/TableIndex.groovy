package sql

import static util.Assertions.*

/**
 * Row identities for one table during one database write. The consumer of
 * the merged row stream owns this index and processes one row at a time.
 * IDs follow first use and are local to this write.
 */
class TableIndex {
    private final String name
    private final Set dimensions
    private final Map<Map, Entry> entries = new HashMap<>()

    private static class Entry {
        final long id
        boolean defined

        Entry(long id) { this.id = id }
    }

    TableIndex(Table table) {
        name = table.name
        dimensions = table.source.dimensions
    }

    /** A reference can reserve the ID before its target row arrives. */
    long idFor(Map key) {
        entryFor(key).id
    }

    long define(Map key) {
        def entry = entryFor(key)
        assertThat(!entry.defined, "Duplicate row in ${name}: ${key}")
        entry.defined = true
        entry.id
    }

    /** Check for dangling references once all input streams have closed. */
    void validate() {
        def missing = entries.find { key, entry -> !entry.defined }
        if (missing != null) {
            throw new IllegalArgumentException("Undefined row in ${name}: ${missing.key}")
        }
    }

    private Entry entryFor(Map key) {
        assertThat(key != null && key.keySet() == dimensions,
            "Invalid key for ${name}: ${key}, expected dimensions ${dimensions}")
        def entry = entries[key]
        if (entry == null) {
            entry = new Entry(entries.size() + 1L)
            entries[new LinkedHashMap(key)] = entry
        }
        entry
    }
}
