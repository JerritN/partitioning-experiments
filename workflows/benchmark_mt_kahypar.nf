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
    graphStage.checkInputs(required: [path: String])
    partitionStage.checkInputs(optional: [options: Map])
    def graphs = channel.fromList(graphStage.runs).map { run ->
        def name = run.inputs.path
        def path = graphDir.resolve(name).normalize()
        assert name.trim() && path.isFile() : "Missing graph for ${run.choices}: ${path}"
        tuple(run.key, [id: name, file: path])
    }

    BUILD_PARTITIONING_TOOLS(params.repository, params.build_threads, [
        mt_kahypar: params.mt_kahypar + [revision: params.mt_kahypar_revision]
    ])
    def requests = partitionStage.withParentOutput(graphs).map { run, graph ->
        def options = [file_format: 'metis'] + run.inputs.getOrDefault('options', [:])
        assert options.file_format == 'metis' : 'Expected a METIS graph'
        def fields = [experiment_name: plan.name, graph_id: graph.id,
                      dimension_choices: util.SqlPlotResult.sortedJson(run.choices), mt_kahypar_options: util.SqlPlotResult.sortedJson(options)]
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
