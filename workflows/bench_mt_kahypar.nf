include { GRAPH_STAGE } from '../subworkflows/stages/graph_stage.nf'
include { BUILD_STAGE as BUILD_PARTITIONER } from '../subworkflows/stages/build_stage.nf'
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
    def inputs = experiment.ExperimentInputs.read(experimentFile)
    def builder = new experiment.ExperimentBuilder(inputs)
    def graph = builder.stage('graph', inputs.stage('graph'))
    def partition = builder.stage('partition', inputs.stage('partition'))
    def partitionBuild = builder.stage('build_partitioner',
        [revision: params.mt_kahypar_revision] + inputs.stages.getOrDefault('build_partitioner', [:]))

    builder.bind(partition, graph: graph, executable: partitionBuild)
    def plan = builder.compile()

    GRAPH_STAGE(plan[graph].requestsWith(), file(params.graph_dir))
    BUILD_PARTITIONER(plan[partitionBuild].requestsWith(), params.repository, params.mt_kahypar, params.build_threads)
    def sources = [(graph): GRAPH_STAGE.out.graph, (partitionBuild): BUILD_PARTITIONER.out.binary]

    def partitions = plan[partition].requestsFrom(sources)
    MT_KAHYPAR_STAGE(partitions)
    def execution = workflow.sessionId.toString()
    def experimentFields = [execution_uid: execution, name: inputs.name, source_filename: experimentFile.name,
        definition_yaml: experimentFile.getText('UTF-8')]
    def experimentTable = new database.Table(name: 'experiments')
    experimentTable.addRow(execution, [:], experimentFields)
    def graphs = new database.Table(name: 'graphs', identity: graph)
    def partitionBuilds = new database.Table(name: 'mt_kahypar_builds', identity: partitionBuild)
    def partitionRuns = new database.Table(name: 'mt_kahypar_runs', identity: partition)
        .references('graph_id', graph, from: 'graph')
        .references('build_id', partitionBuild, from: 'executable')

    WRITE_DATABASE(channel.value(experimentTable).mix(
        graphs.collectRows(GRAPH_STAGE.out.rows),
        partitionBuilds.collectRows(BUILD_PARTITIONER.out.rows),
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
