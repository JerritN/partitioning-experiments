include { GRAPHS } from '../subworkflows/benchmark/graphs.nf'
include { BUILD } from '../subworkflows/benchmark/build.nf'
include { REGIONS } from '../subworkflows/benchmark/regions.nf'
include { EDGES } from '../subworkflows/benchmark/edges.nf'
include { PARTITION } from '../subworkflows/benchmark/partition.nf'
include { RESULTS } from '../subworkflows/benchmark/results.nf'

params {
    experiment: String
    repository: String = "${params.repository_dir}/mt-kahypar"
    graph_dir: String
    build_threads: Integer
}

workflow {
    main:
    def experimentFile = experiment.ExperimentFile.resolve(params.experiment, launchDir, projectDir.resolve('../experiments').normalize())
    def spec = legacy.experiment.ExperimentParameters.read(experimentFile)
    def col = new legacy.relation.Column()
    def localBuild = [repository: params.repository, threads: params.build_threads]

    def graphInput = spec.parameters('graph')
    GRAPHS(graphInput.tuples(col.graph.path), params.graph_dir)
    def graphs = graphInput.attach(col.graph.file.from(GRAPHS.out.graph))

    def targets = ['mt_kahypar', 'natural_cuts']
    def builds = spec.parameters('build', defaults: params.sources.mt_kahypar, overrides: localBuild)
    BUILD(builds.tuples(col.build, targets))
    def tools = builds.select().expand('tool', targets)
        .attach(col.executable.from(BUILD.out.executables))

    def naturalCuts = tools.fix(tool: 'natural_cuts')
    def regionInput = graphs.join(naturalCuts)
        .join(spec.parameters('regions', defaults: [method: 'voronoi-regions', options: [:]]))
    REGIONS(regionInput.tuples(col.executable, col.graph.file, col.regions.method, col.regions.options))
    def regions = regionInput.drop(col.executable).attach(col.regions.partition.from(REGIONS.out.partition))

    def edgeInput = regions.join(naturalCuts)
        .join(spec.parameters('edges', defaults: [method: 'region-cuts', options: [:]]))
    EDGES(edgeInput.tuples(col.executable, col.graph.file, col.regions.partition, col.edges.method, col.edges.options))
    def edges = edgeInput.drop(col.executable).attach(col.edges.file.from(EDGES.out.edges))

    def partitionInput = edges.join(tools.fix(tool: 'mt_kahypar')).join(spec.parameters('partition'))
    PARTITION(partitionInput.tuples(col.executable, col.graph.file, col.edges.file, col.partition.options))

    def graphTable = new database.RelationTable('graphs', graphInput, GRAPHS.out.metadata)
    def buildTable = new database.RelationTable('builds', builds, BUILD.out.metadata)
    def regionTable = new database.RelationTable('voronoi_runs', regionInput, REGIONS.out.metadata)
        .references('graph_id', graphTable)
        .references('build_id', buildTable)
    def edgeTable = new database.RelationTable('natural_edge_runs', edgeInput, EDGES.out.metadata)
        .references('graph_id', graphTable)
        .references('build_id', buildTable)
        .references('region_run_id', regionTable)
    def runs = new database.RelationTable('mt_kahypar_runs', partitionInput, PARTITION.out.metadata)
        .references('graph_id', graphTable)
        .references('build_id', buildTable)
        .references('edge_run_id', edgeTable)

    RESULTS(spec.name, experimentFile, [graphTable, buildTable, regionTable, edgeTable, runs])

    publish:
    run_database = RESULTS.out.result
}

output {
    run_database {
        mode 'copy'
        path { db, experimentName -> db >> "runs_${experimentName}.sqlite" }
    }
}
