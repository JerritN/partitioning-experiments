include { resolveGraphInput; readToolOptions; sortedJson } from '../subworkflows/benchmark_inputs.nf'
include { BUILD_PARTITIONING_TOOLS } from '../subworkflows/build_partitioning_tools.nf'
include { MT_KAHYPAR } from '../modules/mt_kahypar.nf'
include { IMPORT_SQLPLOT_RESULTS } from '../modules/import_sqlplot_results.nf'

params {
    experiment: String
    repository: String = "${params.repository_dir}/mt-kahypar"
    graph_dir: String
    project_path: String
    build_threads: Integer
    mt_kahypar_revision: String
}

workflow {
    main:
    def document = experiment.ExperimentFile.read(file("${params.project_path}/experiments/${params.experiment}", checkIfExists: true))
    def plan = experiment.ExperimentPlanner.plan(experiment.ExperimentParser.parse(document))
    plan.verifyStageSequence(['metis_graph', 'mt_kahypar'])
    def (graphStage, partitionStage) = plan.stages
    def graphDir = file(params.graph_dir)
    def graphs = graphStage.runs.collectEntries { run ->
        [(run.key): resolveGraphInput(run, graphDir, graphStage.id)]
    }

    BUILD_PARTITIONING_TOOLS(params.repository, params.build_threads, [
        mt_kahypar: params.mt_kahypar + [revision: params.mt_kahypar_revision]
    ])
    def requests = channel.fromList(partitionStage.runs).map { run ->
        def graph = graphs[run.parentKey]
        def options = [file_format: 'metis'] + readToolOptions(run, partitionStage.id)
        assert options.file_format == 'metis' : 'Expected a METIS graph'
        def fields = [experiment_name: plan.name, graph_id: graph.id,
                      dimension_choices: sortedJson(run.choices), mt_kahypar_options: sortedJson(options)]
        tuple(run.key, graph.file, options, fields)
    }.combine(BUILD_PARTITIONING_TOOLS.out.mt_kahypar)

    MT_KAHYPAR(requests.map { key, graph, options, _fields, _commit, binary ->
        tuple(key, binary, graph, [], [], options)
    })
    def metadata = requests.map { key, _graph, _options, fields, commit, _binary ->
        tuple(key, fields + [mt_kahypar_commit: commit])
    }
    def records = MT_KAHYPAR.out.result
        .join(metadata, failOnDuplicate: true, failOnMismatch: true)
        .map { _key, result, fields -> util.SqlPlotResult.withFields(result.text, fields) }
        .collectFile(name: 'runs.result', newLine: true, sort: true)
    IMPORT_SQLPLOT_RESULTS(records, 'runs')

    publish:
    run_database = IMPORT_SQLPLOT_RESULTS.out.database
}

output {
    run_database {
        mode 'copy'
    }
}
