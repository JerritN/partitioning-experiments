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
    def inputs = experiment.ExperimentInputs.read(experimentFile)
    def builder = new experiment.ExperimentBuilder(inputs)
    def graph = builder.stage('graph', inputs.stage('graph'))
    def extract = builder.stage('extract', inputs.stage('extract'))
    def filter = builder.stage('filter', inputs.stage('filter'))
    def partition = builder.stage('partition', inputs.stage('partition'))
    def filterBuild = builder.stage('build_filter',
        [revision: params.region_filter_revision] + inputs.stages.getOrDefault('build_filter', [:]))
    def partitionBuild = builder.stage('build_partitioner',
        [revision: params.mt_kahypar_revision] + inputs.stages.getOrDefault('build_partitioner', [:]))

    builder.bind(extract, graph: graph)
    builder.bind(filter, graph: extract, executable: filterBuild)
    builder.bind(partition, graph: extract, edges: filter, executable: partitionBuild)
    def plan = builder.compile()

    GRAPH_STAGE(plan[graph].requestsWith(), file(params.graph_dir))
    BUILD_FILTER_STAGE(plan[filterBuild].requestsWith(), params.repository, params.region_filter, params.build_threads)
    BUILD_PARTITIONER_STAGE(plan[partitionBuild].requestsWith(), params.repository, params.mt_kahypar, params.build_threads)
    def sources = [
        (graph): GRAPH_STAGE.out.graph,
        (filterBuild): BUILD_FILTER_STAGE.out.binary,
        (partitionBuild): BUILD_PARTITIONER_STAGE.out.binary
    ]

    EXTRACT_BFS_STAGE(plan[extract].requestsFrom(sources))
    sources += [(extract): EXTRACT_BFS_STAGE.out.graph]

    REGION_FILTER_STAGE(plan[filter].requestsFrom(sources))
    sources += [(filter): REGION_FILTER_STAGE.out.edges]

    MT_KAHYPAR_STAGE(plan[partition].requestsFrom(sources))

    def execution = workflow.sessionId.toString()
    def experimentFields = [execution_uid: execution, name: inputs.name, source_filename: experimentFile.name,
        definition_yaml: experimentFile.getText('UTF-8')]
    def experimentTable = new database.Table(name: 'experiments')
    experimentTable.addRow(execution, [:], experimentFields)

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
    run_database = WRITE_DATABASE.out.database.map { file -> tuple(file, inputs.name) }
}

output {
    run_database {
        mode 'copy'
        path { db, experimentName -> db >> "runs_${experimentName}.sqlite" }
    }
}
