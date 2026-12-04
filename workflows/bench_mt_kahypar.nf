include { EXPERIMENT_TABLE } from '../subworkflows/experiment_table.nf'
include { BUILD_PARTITIONING_TOOLS } from '../subworkflows/build_partitioning_tools.nf'
include { MT_KAHYPAR } from '../modules/mt_kahypar.nf'
include { WRITE_SQLITE_DATABASE } from '../modules/write_sqlite_database.nf'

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
    def experimentPath = "${params.project_path}/experiments/${params.experiment}"
    def experimentFile = file(experimentPath, checkIfExists: true)
    def document = experiment.ExperimentFile.read(experimentFile)
    def definition = experiment.ExperimentParser.parse(document)
    def plan = experiment.ExperimentPlanner.plan(definition)

    plan.verifyStageSequence(['metis_graph', 'mt_kahypar'])
    def (graphStage, partitionStage) = plan.stages
    graphStage.checkInputs(required: [path: String])
    partitionStage.checkInputs(optional: [options: Map])

    def graphDir = file(params.graph_dir)
    def filesByPath = graphStage.runs.collectEntries { run ->
        def name = run.inputs.path
        def path = graphDir.resolve(name).normalize()
        assert name.trim() && path.isFile() : "Missing graph for ${run.choices}: ${path}"
        [(name): path]
    }
    def graphs = channel.fromList(graphStage.runs).map { run -> tuple(run.key, filesByPath[run.inputs.path]) }

    BUILD_PARTITIONING_TOOLS(params.repository, params.build_threads, [
        mt_kahypar: params.mt_kahypar + [revision: params.mt_kahypar_revision]
    ])
    def partitionBinary = BUILD_PARTITIONING_TOOLS.out.mt_kahypar.map { _commit, binary -> tuple(binary) }
    def partitionCommit = BUILD_PARTITIONING_TOOLS.out.mt_kahypar.map { commit, _binary -> tuple(commit) }


    def defaults = [file_format: 'metis']
    def optionsByRun = partitionStage.runs.collectEntries { run ->
        def options = defaults + run.inputs.getOrDefault('options', [:])
        assert options.file_format == 'metis' : 'Expected a METIS graph'
        [(run.key): options]
    }
    def partitionInputs = partitionStage.withParentOutput(graphs)
        .combine(partitionBinary)
        .map { run, graph, binary ->
            tuple(run.key, binary, graph, [], [], optionsByRun[run.key])
        }
    MT_KAHYPAR(partitionInputs)
    def results = MT_KAHYPAR.out.result

    EXPERIMENT_TABLE(plan.name, experimentFile)

    def graphTable = channel.fromList(filesByPath.entrySet().toList()).map { entry ->
        groovy.json.JsonOutput.toJson([graph_id: entry.key] + util.FileUtils.metisCounts(entry.value))
    }.collectFile(name: 'graphs.jsonl', newLine: true, sort: true)

    def partitionTable = results
        .combine(partitionCommit)
        .map { key, result, commit -> 
            def run = partitionStage.runForKey(key)
            def options = optionsByRun[key]
            def resultRow = util.SqlPlotResult.parse(result.text)
            def row = util.SqlPlotResult.mergeFields(resultRow, [
                experiment_id: 1,
                graph_id: graphStage.runForKey(run.parentKey).inputs.path,
                dimension_choices: util.SqlPlotResult.sortedJson(run.choices),
                mt_kahypar_options: util.SqlPlotResult.sortedJson(options),
                mt_kahypar_commit: commit,
            ])
            groovy.json.JsonOutput.toJson(row)
        }.collectFile(name: 'mt_kahypar_runs.jsonl', newLine: true, sort: true)

    WRITE_SQLITE_DATABASE(EXPERIMENT_TABLE.out.table.mix(graphTable, partitionTable).toList())

    publish:
    run_database = WRITE_SQLITE_DATABASE.out.database.map { db -> tuple(db, plan.name, experimentFile.name) }
}

output {
    run_database {
        mode 'copy'
        path { db, experimentName, experimentFileName -> db >> "${experimentFileName}/runs_${experimentName}.sqlite" }
    }
}
