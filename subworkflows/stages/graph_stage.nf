/**
 * Resolves METIS inputs and records one graphs row per planned run.  
 *
 * **Inputs**  
 * `requests`: Resolved path and graph directory.
 *
 * **Outputs**  
 * `graph`: (run key, graph file).  
 * `rows`: (run key, references, graph path and counts).  
 */
workflow GRAPH_STAGE {
    take:
    requests

    main:
    graphs = requests.map { request ->
        def name = request.parameters.path
        assert name instanceof String && name.trim() : "Expected a graph path for ${request.key}"
        def path = file(request.parameters.directory).resolve(name).normalize()
        assert path.isFile() : "Missing graph: ${path}"
        tuple(request, name, path)
    }
    emit:
    graph = graphs.map { request, _name, path -> tuple(request.key, path) }
    rows = graphs.map { request, name, path -> request.metadataRow([path: name] + util.FileUtils.metisCounts(path)) }
}
