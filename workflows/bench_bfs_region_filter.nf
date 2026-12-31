include { GRAPHS } from '../subworkflows/benchmark/graphs.nf'
include { BUILD as BUILD_PARTITIONER; BUILD as BUILD_FILTER } from '../subworkflows/benchmark/build.nf'
include { EXTRACT } from '../subworkflows/benchmark/extract.nf'
include { FILTER } from '../subworkflows/benchmark/filter.nf'
include { PARTITION } from '../subworkflows/benchmark/partition.nf'
include { RESULTS } from '../subworkflows/benchmark/results.nf'

params {
    experiment: String
    repository: String = "${params.repository_dir}/mt-kahypar"
    graph_dir: String
    build_threads: Integer
    region_filter_revision: String
    mt_kahypar_revision: String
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

    def builds = spec.parameters('build_partitioner', overrides: localBuild,
        defaults: params.sources.partitioner + [revision: params.mt_kahypar_revision])
    BUILD_PARTITIONER(builds.tuples(col.build_partitioner, ['mt_kahypar']))
    def tools = builds.select().expand('tool', ['mt_kahypar'])
        .attach(col.executable.from(BUILD_PARTITIONER.out.executables))

    def extractInput = graphs.join(spec.parameters('extract', defaults: [options: [:]]))
    EXTRACT(extractInput.tuples(col.graph.file, col.extract.target_weight, col.extract.options))
    def extracts = extractInput.attach(col.extract.file.from(EXTRACT.out.graph))

    def filterBuilds = spec.parameters('build_filter', overrides: localBuild,
        defaults: params.sources.filter + [revision: params.region_filter_revision])
    BUILD_FILTER(filterBuilds.tuples(col.build_filter, ['region_filter']))
    def filterTools = filterBuilds.select().expand('tool', ['region_filter'])
        .attach(col.executable.from(BUILD_FILTER.out.executables))

    def filterInput = extracts.join(filterTools.fix(tool: 'region_filter'))
        .join(spec.parameters('filter', defaults: [options: [:]]))
    FILTER(filterInput.tuples(col.executable, col.extract.file, col.filter.options))
    def edges = filterInput.drop(col.executable).attach(col.edges.file.from(FILTER.out.edges))

    def partitionInput = edges.join(tools.fix(tool: 'mt_kahypar')).join(spec.parameters('partition'))
    PARTITION(partitionInput.tuples(col.executable, col.extract.file, col.edges.file, col.partition.options))

    def graphTable = new database.RelationTable('graphs', graphInput, GRAPHS.out.metadata)
    def buildTable = new database.RelationTable('mt_kahypar_builds', builds, BUILD_PARTITIONER.out.metadata)
    def extractTable = new database.RelationTable('bfs_extractions', extractInput, EXTRACT.out.metadata)
        .references('graph_id', graphTable)
    def filterBuildTable = new database.RelationTable('region_filter_builds', filterBuilds, BUILD_FILTER.out.metadata)
    def filterTable = new database.RelationTable('region_filter_runs', filterInput, FILTER.out.metadata)
        .references('extraction_id', extractTable)
        .references('build_id', filterBuildTable)
    def runs = new database.RelationTable('mt_kahypar_runs', partitionInput, PARTITION.out.metadata)
        .references('extraction_id', extractTable)
        .references('build_id', buildTable)
        .references('filter_run_id', filterTable)

    RESULTS(spec.name, experimentFile, [graphTable, buildTable, extractTable, filterBuildTable, filterTable, runs])

    publish:
    run_database = RESULTS.out.result
}

output {
    run_database {
        mode 'copy'
        path { db, experimentName -> db >> "runs_${experimentName}.sqlite" }
    }
}
