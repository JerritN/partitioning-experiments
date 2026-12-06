/**
 * Resolves METIS inputs and records one graphs row per distinct input path.  
 *
 * **Inputs**  
 * `stage`, `directory`: Graph plan and graph directory.  
 *
 * **Outputs**  
 * `graph`: (run key, graph ID, graph file).  
 * `table`: The graphs JSON Lines file.  
 */
workflow GRAPH_STAGE {
    take:
    stage
    directory

    main:
    graphs = stage.requestsWith().map { run, unused ->
        def name = run.inputs.path
        assert name instanceof String && name.trim() : "Expected a graph path for ${run.key}"
        def path = directory.resolve(name).normalize()
        assert path.isFile() : "Missing graph: ${path}"
        tuple(run.key, name, path)
    }
    rows = graphs.map { key, name, path -> tuple(name, path) }.unique()
        .map { name, path -> groovy.json.JsonOutput.toJson([graph_id: name] + util.FileUtils.metisCounts(path)) }
        .collectFile(name: 'graphs.jsonl', newLine: true, sort: true)

    emit:
    graph = graphs
    table = rows
}
