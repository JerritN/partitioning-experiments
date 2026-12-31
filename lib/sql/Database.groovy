package sql

import legacy.relation.Relation
import static util.Assertions.*

/** A declaration only. Validation never subscribes to a relation. */
class Database {
    private final Map<String, Table> registered = [:]

    Collection<Table> getTables() { Collections.unmodifiableCollection(registered.values()) }

    Table table(String name, Relation source) {
        assertThat(name ==~ /[a-z][a-z0-9_]*/ && !name.startsWith('sqlite_'), "Invalid table name: ${name}")
        assertThat(!registered.containsKey(name), "Duplicate table: ${name}")
        assertThat(source != null, "Missing relation for ${name}")
        registered[name] = new Table(name, source)
    }

    /** Check after all references have been declared, in any registration order. */
    void validate() {
        def done = new HashSet()
        def active = new LinkedHashSet()
        tables.each { visit(it, active, done) }
    }

    private void visit(Table table, Set active, Set done) {
        if (done.contains(table)) return
        assertThat(registered[table.name].is(table), "Unregistered table: ${table.name}")
        assertThat(active.add(table), "Cyclic reference: ${(active*.name + table.name).join(' -> ')}")
        table.references.values().each { visit(it.target, active, done) }
        active.remove(table)
        done.add(table)
    }
}
