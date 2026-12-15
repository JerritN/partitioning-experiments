/** Resolve graph paths locally. All process inputs are ordinary keyed channels. */
def graphFiles(spec, directory) {
    def root = file(directory)
    return spec.parameters('graph').withColumn('graph.file') { row ->
        def name = row['graph.params'].path
        assert name instanceof String && name.trim() : "Expected a graph path for ${row.key}"
        def path = root.resolve(name).normalize()
        assert path.isFile() : "Missing graph: ${path}"
        path
    }
}

/** Adapt the original single-target configurations to BUILD_TOOLS. */
def singleBuild(spec, group, repository, threads, revision, name, tool) {
    def defaults = [revision: revision, preset: tool.cmake_preset,
        definitions: tool.definitions ?: [:], tools: [(name): tool]]
    return spec.parameters(group, defaults: defaults, overrides: [repository: repository, threads: threads])
        .rename([("${group}.params".toString()): 'build.params'])
        .withColumn('build.targets') { row -> [name] }
}

/** One execution per build, one addressable output per tool. */
def toolFiles(builds, executables) {
    def files = executables.map { key, name, binary -> tuple(key + [tool: name], binary) }
    return builds.expand('tool') { row -> row['build.targets'] }
        .select().extend('build.executable': files)
}

/** Project keys onto each referenced relation's original dimensions. */
def resultTable(name, data, references, Closure fields) {
    def table = new database.Table(name: name)
    def projections = references.collectEntries { column, target ->
        def dimensions = target[1].dimensions
        assert data.dimensions.containsAll(dimensions) : "Missing dimensions for ${name}.${column}"
        table.references(column, target[0])
        [(column): dimensions]
    }
    return table.collectRows(data.rows.map { row ->
        def keys = projections.collectEntries { column, dimensions -> [(column): row.key.subMap(dimensions)] }
        def choices = [dimension_choices: util.SqlPlotResult.sortedJson(row.key)]
        tuple(row.key, keys, util.SqlPlotResult.mergeFields(fields.call(row), choices))
    })
}

def graphTable(graphs) {
    return resultTable('graphs', graphs, [:]) { row ->
        [path: row['graph.params'].path] + util.FileUtils.metisCounts(row['graph.file'])
    }
}

def buildTable(name, builds, completed) {
    def data = builds.extend('build.result': completed.map { key, commit, options ->
        tuple(key, [commit_sha: commit, build_options: util.SqlPlotResult.sortedJson(options)])
    })
    return resultTable(name, data, [:]) { row ->
        def source = row['build.params']
        row['build.result'] + [requested_revision: source.revision, repository: source.repository,
            tools: groovy.json.JsonOutput.toJson(row['build.targets'])]
    }
}

def partitionOptions(options, guided) {
    def defaults = [file_format: 'metis']
    if (guided) defaults += [edge_metadata_type: 'natural_edge', c_rating_edge_metadata: 'ignore']
    def opts = defaults + (options ?: [:])
    assert opts.file_format == 'metis' : 'Expected a METIS graph'
    assert !guided || opts.edge_metadata_type == 'natural_edge' : 'Expected natural-edge metadata'
    return opts
}

def partitionTable(partitions, references) {
    return resultTable('mt_kahypar_runs', partitions, references) { row ->
        def fields = [mt_kahypar_options: util.SqlPlotResult.sortedJson(row['partition.options'])]
        if (row.values.containsKey('partition.cut_edges')) {
            fields.natural_edges_cut = util.FileUtils.countRows(row['partition.cut_edges'])
        }
        util.SqlPlotResult.mergeFields(util.SqlPlotResult.parseTyped(row['partition.result'].text), fields)
    }
}
