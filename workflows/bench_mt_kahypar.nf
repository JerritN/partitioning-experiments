include { GRAPHS } from '../subworkflows/benchmark/graphs.nf'
include { BUILD } from '../subworkflows/benchmark/build.nf'
include { PARTITION } from '../subworkflows/benchmark/partition.nf'
include { RESULTS } from '../subworkflows/benchmark/results.nf'

params {
    experiment: String
    repository: String = "${params.repository_dir}/mt-kahypar"
    graph_dir: String
    build_threads: Integer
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
    BUILD(builds.tuples(col.build_partitioner, ['mt_kahypar']))
    def tools = builds.select().expand('tool', ['mt_kahypar'])
        .attach(col.executable.from(BUILD.out.executables))

    def partitionInput = graphs.join(tools.fix(tool: 'mt_kahypar')).join(spec.parameters('partition'))
    PARTITION(partitionInput.tuples(col.executable, col.graph.file, [], col.partition.options))

    def graphTable = new database.RelationTable('graphs', graphInput, GRAPHS.out.metadata)
    def buildTable = new database.RelationTable('mt_kahypar_builds', builds, BUILD.out.metadata)
    def runs = new database.RelationTable('mt_kahypar_runs', partitionInput, PARTITION.out.metadata)
        .references('graph_id', graphTable)
        .references('build_id', buildTable)

    RESULTS(spec.name, experimentFile, [graphTable, buildTable, runs])

    publish:
    run_database = RESULTS.out.result
}

output {
    run_database {
        mode 'copy'
        path { db, experimentName -> db >> "runs_${experimentName}.sqlite" }
    }
}
