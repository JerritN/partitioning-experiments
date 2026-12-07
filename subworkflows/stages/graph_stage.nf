/**
 * Resolves METIS inputs and records one graphs row per planned run.  
 *
 * **Inputs**  
 * `requests`, `directory`: Graph plan and graph directory.  
 *
 * **Outputs**  
 * `graph`: (run key, graph file).  
 * `rows`: (run key, references, graph path and counts).  
 */
workflow GRAPH_STAGE {
    take:
    requests
    directory

    main:
    graphs = requests.map { run, _unused ->
        def name = run.inputs.path
        assert name instanceof String && name.trim() : "Expected a graph path for ${run.key}"
        def path = directory.resolve(name).normalize()
        assert path.isFile() : "Missing graph: ${path}"
        tuple(run, name, path)
    }
    emit:
    graph = graphs.map { run, _name, path -> tuple(run.key, path) }
    rows = graphs.map { run, name, path -> run.metadataRow([path: name] + util.FileUtils.metisCounts(path)) }
}
