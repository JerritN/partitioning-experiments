include { GRAPH_STAGE } from '../subworkflows/stages/graph_stage.nf'
include { BUILD_STAGE as BUILD_PARTITIONER_STAGE } from '../subworkflows/stages/build_stage.nf'
include { MT_KAHYPAR_STAGE } from '../subworkflows/stages/mt_kahypar_stage.nf'
include { WRITE_DATABASE } from '../subworkflows/write_database.nf'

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
    def parameters = experiment.ExperimentParameters.read(experimentFile)
    def builder = new experiment.ExperimentBuilder(parameters)
    def graph = builder.stage('graph', overrides: [directory: params.graph_dir])
    def partition = builder.stage('partition')
    def partitionBuild = builder.stage('build_partitioner',
        defaults: [revision: params.mt_kahypar_revision, preset: params.mt_kahypar.cmake_preset,
            definitions: params.mt_kahypar.definitions ?: [:], tools: [mt_kahypar: params.mt_kahypar]],
        overrides: [repository: params.repository, threads: params.build_threads])

    builder.bind(partition, graph: graph.out.graph,
        executable: partitionBuild.out.executables.select('mt_kahypar'))

    def experiment = builder.compile()
    GRAPH_STAGE(experiment.requests(graph))
    experiment.register(graph, GRAPH_STAGE.out)
    BUILD_PARTITIONER_STAGE(experiment.requests(partitionBuild))
    experiment.register(partitionBuild, BUILD_PARTITIONER_STAGE.out)
    MT_KAHYPAR_STAGE(experiment.requests(partition))
    experiment.register(partition, MT_KAHYPAR_STAGE.out)

    def session = workflow.sessionId.toString()
    def experimentFields = [execution_uid: session, name: parameters.name, source_filename: experimentFile.name,
        definition_yaml: experimentFile.getText('UTF-8')]
    def experimentTable = new database.Table(name: 'experiments')
    experimentTable.addRow(session, [:], experimentFields)

    def graphs = new database.Table(name: 'graphs', identity: graph)
    def partitionBuilds = new database.Table(name: 'mt_kahypar_builds', identity: partitionBuild)
    def partitionRuns = new database.Table(name: 'mt_kahypar_runs', identity: partition)
        .references('graph_id', graph, from: 'graph')
        .references('build_id', partitionBuild, from: 'executable')

    WRITE_DATABASE(channel.value(experimentTable).mix(
        graphs.collectRows(GRAPH_STAGE.out.rows),
        partitionBuilds.collectRows(BUILD_PARTITIONER_STAGE.out.rows),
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
