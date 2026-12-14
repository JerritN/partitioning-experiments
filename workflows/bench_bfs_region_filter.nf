include { EXTRACT_BFS_STAGE } from '../subworkflows/stages/extract_bfs_stage.nf'
include { GRAPH_STAGE } from '../subworkflows/stages/graph_stage.nf'
include { BUILD_STAGE as BUILD_FILTER_STAGE; BUILD_STAGE as BUILD_PARTITIONER_STAGE } from '../subworkflows/stages/build_stage.nf'
include { REGION_FILTER_STAGE } from '../subworkflows/stages/region_filter_stage.nf'
include { MT_KAHYPAR_STAGE } from '../subworkflows/stages/mt_kahypar_stage.nf'
include { WRITE_DATABASE } from '../subworkflows/write_database.nf'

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
    def parameters = experiment.ExperimentParameters.read(experimentFile)
    def builder = new experiment.ExperimentBuilder(parameters)
    def graph = builder.stage('graph', overrides: [directory: params.graph_dir])
    def extract = builder.stage('extract')
    def filter = builder.stage('filter')
    def partition = builder.stage('partition')
    def filterBuild = builder.stage('build_filter',
        defaults: [revision: params.region_filter_revision, preset: params.region_filter.cmake_preset,
            definitions: params.region_filter.definitions ?: [:], tools: [region_filter: params.region_filter]],
        overrides: [repository: params.repository, threads: params.build_threads])
    def partitionBuild = builder.stage('build_partitioner',
        defaults: [revision: params.mt_kahypar_revision, preset: params.mt_kahypar.cmake_preset,
            definitions: params.mt_kahypar.definitions ?: [:], tools: [mt_kahypar: params.mt_kahypar]],
        overrides: [repository: params.repository, threads: params.build_threads])

    builder.bind(extract, graph: graph.out.graph)
    builder.bind(filter, graph: extract.out.graph,
        executable: filterBuild.out.executables.select('region_filter'))
    builder.bind(partition, graph: extract.out.graph, edges: filter.out.edges,
        executable: partitionBuild.out.executables.select('mt_kahypar'))

    def experiment = builder.compile()
    GRAPH_STAGE(experiment.requests(graph))
    experiment.register(graph, GRAPH_STAGE.out)
    BUILD_FILTER_STAGE(experiment.requests(filterBuild))
    experiment.register(filterBuild, BUILD_FILTER_STAGE.out)
    BUILD_PARTITIONER_STAGE(experiment.requests(partitionBuild))
    experiment.register(partitionBuild, BUILD_PARTITIONER_STAGE.out)
    EXTRACT_BFS_STAGE(experiment.requests(extract))
    experiment.register(extract, EXTRACT_BFS_STAGE.out)
    REGION_FILTER_STAGE(experiment.requests(filter))
    experiment.register(filter, REGION_FILTER_STAGE.out)
    MT_KAHYPAR_STAGE(experiment.requests(partition))
    experiment.register(partition, MT_KAHYPAR_STAGE.out)

    def session = workflow.sessionId.toString()
    def experimentFields = [execution_uid: session, name: parameters.name, source_filename: experimentFile.name,
        definition_yaml: experimentFile.getText('UTF-8')]
    def experimentTable = new database.Table(name: 'experiments')
    experimentTable.addRow(session, [:], experimentFields)

    def graphs = new database.Table(name: 'graphs', identity: graph)
    def extractions = new database.Table(name: 'bfs_extractions', identity: extract)
        .references('graph_id', graph, from: 'graph')
    def filterBuilds = new database.Table(name: 'region_filter_builds', identity: filterBuild)
    def partitionBuilds = new database.Table(name: 'mt_kahypar_builds', identity: partitionBuild)
    def filters = new database.Table(name: 'region_filter_runs', identity: filter)
        .references('extraction_id', extract, from: 'graph')
        .references('build_id', filterBuild, from: 'executable')
    def partitionRuns = new database.Table(name: 'mt_kahypar_runs', identity: partition)
        .references('extraction_id', extract, from: 'graph')
        .references('build_id', partitionBuild, from: 'executable')
        .references('filter_run_id', filter, from: 'edges')

    WRITE_DATABASE(channel.value(experimentTable).mix(
        graphs.collectRows(GRAPH_STAGE.out.rows),
        extractions.collectRows(EXTRACT_BFS_STAGE.out.rows),
        filterBuilds.collectRows(BUILD_FILTER_STAGE.out.rows),
        partitionBuilds.collectRows(BUILD_PARTITIONER_STAGE.out.rows),
        filters.collectRows(REGION_FILTER_STAGE.out.rows),
        partitionRuns.collectRows(MT_KAHYPAR_STAGE.out.rows)
    ))

    publish:
    run_database = WRITE_DATABASE.out.database.map { file -> tuple(file, parameters.name) }
}

output {
    run_database {
        mode 'copy'
        path { db, experimentName -> db >> "runs_${experimentName}.sqlite" }
    }
}
