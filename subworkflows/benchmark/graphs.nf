/** Resolve (key, graph path) relative to the configured graph directory. */
workflow GRAPHS {
    take:
    requests
    directory

    main:
    def root = file(directory)
    resolved = requests.map { key, name ->
        assert name instanceof String && name.trim() : "Expected a graph path for ${key}"
        def path = root.resolve(name).normalize()
        assert path.isFile() : "Missing graph: ${path}"
        tuple(key, name, path)
    }

    emit:
    graph = resolved.map { key, _name, path -> tuple(key, path) }
    metadata = resolved.map { key, name, path -> tuple(key, [path: name] + util.FileUtils.metisCounts(path)) }
}
