include { graphFiles; toolFiles; resultTable; graphTable; buildTable; partitionOptions; partitionTable; singleBuild } from './lib/benchmark.nf'
include { MT_KAHYPAR } from '../modules/mt_kahypar.nf'
include { WRITE_DATABASE } from '../subworkflows/write_database.nf'
include { BUILD_TOOLS as BUILD_PARTITIONER } from '../subworkflows/build/build_tools.nf'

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
    def spec = experiment.ExperimentParameters.read(experimentFile)
    def graphs = graphFiles(spec, params.graph_dir)

    def builds = singleBuild(spec, 'build_partitioner', params.repository, params.build_threads,
        params.mt_kahypar_revision, 'mt_kahypar', params.mt_kahypar)
    BUILD_PARTITIONER(builds.tuples('build.params', 'build.targets'))
    def tools = toolFiles(builds, BUILD_PARTITIONER.out.executables)

    def partitionInput = graphs.join(tools.fix(tool: 'mt_kahypar'))
        .join(spec.parameters('partition'))
        .withColumn('partition.options') { row -> partitionOptions(row['partition.params'].options, false) }
    MT_KAHYPAR(partitionInput.rows.map { row ->
        tuple(row.key, row['build.executable'], row['graph.file'], [], [], row['partition.options'])
    })
    def partitions = partitionInput.extend('partition.result': MT_KAHYPAR.out.result,
        'partition.file': MT_KAHYPAR.out.partition)

    def session = workflow.sessionId.toString()
    def experimentFields = [execution_uid: session, name: spec.name, source_filename: experimentFile.name,
        definition_yaml: experimentFile.getText('UTF-8')]
    def experimentTable = new database.Table(name: 'experiments')
    experimentTable.addRow(session, [:], experimentFields)

    def runs = partitionTable(partitions, [
        graph_id: ['graphs', graphs],
        build_id: ['mt_kahypar_builds', builds]
    ])

    WRITE_DATABASE(channel.value(experimentTable).mix(
        graphTable(graphs),
        buildTable('mt_kahypar_builds', builds, BUILD_PARTITIONER.out.builds),
        runs
    ))

    publish:
    run_database = WRITE_DATABASE.out.database.map { file -> tuple(file, spec.name) }
}

output {
    run_database {
        mode 'copy'
        path { db, experimentName -> db >> "runs_${experimentName}.sqlite" }
    }
}
