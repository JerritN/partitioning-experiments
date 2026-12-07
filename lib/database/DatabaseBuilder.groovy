package database

/** Resolve logical table and row identities for a collection of populated tables. */
class DatabaseBuilder {
    static Map build(List<Table> tables) {
        assert tables : 'Provide at least one table'
        def byIdentity = tables.collectEntries { table -> [(table.identity): table] }
        assert byIdentity.size() == tables.size() : "Duplicate table identities: ${tables*.identity}"
        assert tables*.name.toSet().size() == tables.size() : "Duplicate SQL names: ${tables*.name}"
        def target = { identity ->
            assert byIdentity.containsKey(identity) : "Unknown table identity: ${identity}"
            byIdentity[identity]
        }
        def statements = tables.collect { table -> table.createStatement { identity -> target(identity).name } }
        def lines = tables.collectEntries { table ->
            [(table.name): table.jsonLines { identity, key -> target(identity).idFor(key) }]
        }
        [schema: statements.join('\n') + '\n', rows: lines]
    }
}
