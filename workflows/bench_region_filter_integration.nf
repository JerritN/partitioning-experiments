include { BENCHMARK_INPUT_TABLES } from '../subworkflows/benchmark_input_tables.nf'
include { COPY_FILE } from '../modules/copy_file.nf'
include { BUILD_PARTITIONING_TOOLS } from '../subworkflows/build_partitioning_tools.nf'
include { REGION_FILTER } from '../modules/region_filter.nf'
include { TAKE_COLUMNS } from '../modules/take_columns.nf'
include { MT_KAHYPAR } from '../modules/mt_kahypar.nf'
include { MEASURE_NATURAL_EDGE_CUTS } from '../subworkflows/measure_natural_edge_cuts.nf'
include { WRITE_SQLITE_DATABASE } from '../modules/write_sqlite_database.nf'

params {
    experiment: String
    repository: String = "${params.repository_dir}/mt-kahypar"
    graph_dir: String
    project_path: String
    build_threads: Integer
    region_filter_revision: String
    mt_kahypar_revision: String
}

workflow {
    main:
    def experimentPath = "${params.project_path}/experiments/${params.experiment}"
    def experimentFile = file(experimentPath, checkIfExists: true)
    def definitionYaml = experimentFile.getText('UTF-8')
    def document = experiment.ExperimentFile.parse(experimentFile, definitionYaml)
    def definition = experiment.ExperimentParser.parse(document)
    def experimentPlan = experiment.ExperimentPlanner.plan(definition)

    experimentPlan.verifyStageSequence(['metis_graph', 'region_filter', 'mt_kahypar'])
    def (graphStage, filterStage, partitionStage) = experimentPlan.stages
    graphStage.checkInputs(required: [path: String])
    filterStage.checkInputs(optional: [options: Map])
    partitionStage.checkInputs(optional: [options: Map])

    def graphDir = file(params.graph_dir)
    def graphFiles = graphStage.runs.collectEntries { run ->
        def name = run.inputs.path
        def path = graphDir.resolve(name).normalize()
        assert name.trim() && path.isFile() : "Missing graph for ${run.choices}: ${path}"
        [(run.key): path]
    }
    def graphs = channel.fromList(graphFiles.collect { key, path -> tuple(key, path) })

    BUILD_PARTITIONING_TOOLS(params.repository, params.build_threads, [
        region_filter: params.region_filter + [revision: params.region_filter_revision],
        mt_kahypar: params.mt_kahypar + [revision: params.mt_kahypar_revision]
    ])
    def partitionBinary = BUILD_PARTITIONING_TOOLS.out.mt_kahypar.map { _commit, binary -> tuple(binary) }
    def filterBinary = BUILD_PARTITIONING_TOOLS.out.region_filter.map { _commit, binary -> tuple(binary) }
    def partitionCommit = BUILD_PARTITIONING_TOOLS.out.mt_kahypar.map { commit, _binary -> tuple(commit) }
    def filterCommit = BUILD_PARTITIONING_TOOLS.out.region_filter.map { commit, _binary -> tuple(commit) }

    def filterInputs = filterStage.withParentOutput(graphs)
        .combine(filterBinary)
        .map { run, graph, binary -> tuple(run.key, binary, graph, run.inputs.getOrDefault('options', [:])) }
    REGION_FILTER(filterInputs)
    TAKE_COLUMNS(REGION_FILTER.out.cut_edges, [1, 2])
    def naturalEdges = TAKE_COLUMNS.out.output

    def defaults = [file_format: 'metis', edge_metadata_type: 'natural_edge', c_rating_edge_metadata: 'ignore']
    def optionsByRun = partitionStage.runs.collectEntries { run ->
        def options = defaults + run.inputs.getOrDefault('options', [:])
        assert options.file_format == 'metis' && options.edge_metadata_type == 'natural_edge' :
            "Expected METIS input with natural-edge metadata for ${run.choices}"
        [(run.key): options]
    }
    def partitionInputs = partitionStage.withParentOutput(naturalEdges)
        .combine(partitionBinary)
        .map { run, edges, binary ->
            def filter = filterStage.runForKey(run.parentKey)
            tuple(run.key, binary, graphFiles[filter.parentKey], [], edges, optionsByRun[run.key])
        }
    MT_KAHYPAR(partitionInputs)
    def partitions = MT_KAHYPAR.out.partition
    def partitionResults = MT_KAHYPAR.out.result

    def partitionKeysByFilter = partitionStage.runs.groupBy { run -> run.parentKey }
        .collectEntries { key, runs -> [(key): runs.collect { run -> run.key }] }
    MEASURE_NATURAL_EDGE_CUTS(naturalEdges, partitions, partitionKeysByFilter)
    def cutEdges = MEASURE_NATURAL_EDGE_CUTS.out.cut_edges
    def totalEdges = MEASURE_NATURAL_EDGE_CUTS.out.total_edges

    // IDs follow plan order and only identify runs inside this database.
    def filterIds = filterStage.runs.withIndex().collectEntries { run, i -> [(run.key): i + 1] }
    def partitionIds = partitionStage.runs.withIndex().collectEntries { run, i -> [(run.key): i + 1] }

    def filtersOut = totalEdges
        .combine(filterCommit)
        .map { key, total, commit ->
            def run = filterStage.runForKey(key)
            def options = run.inputs.getOrDefault('options', [:])
            def row = [
                filter_run_id: filterIds[key],
                experiment_id: 1,
                graph_id: graphStage.runForKey(run.parentKey).inputs.path,
                dimension_choices: util.SqlPlotResult.sortedJson(run.choices),
                region_filter_options: util.SqlPlotResult.sortedJson(options),
                region_filter_k: options.k,
                region_filter_u: options.U,
                region_filter_commit: commit,
                total_natural_edges: total
            ]
            groovy.json.JsonOutput.toJson(row)
        }.collectFile(name: 'region_filter_runs.jsonl', newLine: true, sort: true)

    def partitionsOut = partitionResults
        .join(cutEdges, failOnDuplicate: true, failOnMismatch: true)
        .combine(partitionCommit)
        .map { key, result, cut, commit ->
            def run = partitionStage.runForKey(key)
            def filter = filterStage.runForKey(run.parentKey)
            def options = optionsByRun[key]
            def resultRow = util.SqlPlotResult.parse(result.text)
            def row = util.SqlPlotResult.mergeFields(resultRow, [
                partition_run_id: partitionIds[key],
                filter_run_id: filterIds[filter.key],
                dimension_choices: util.SqlPlotResult.sortedJson(run.choices),
                mt_kahypar_options: util.SqlPlotResult.sortedJson(options),
                mt_kahypar_commit: commit,
                natural_edges_cut: cut
            ])
            groovy.json.JsonOutput.toJson(row)
        }.collectFile(name: 'region_filter_partition_runs.jsonl', newLine: true, sort: true)
    BENCHMARK_INPUT_TABLES(experimentPlan.name, experimentFile.name, definitionYaml, workflow.sessionId,
        filterCommit.combine(partitionCommit), graphStage, graphFiles)
    WRITE_SQLITE_DATABASE(filtersOut.mix(partitionsOut, BENCHMARK_INPUT_TABLES.out.tables).toList())

    COPY_FILE(experimentFile)

    publish:
    run_database = WRITE_SQLITE_DATABASE.out.database.map { db -> tuple(db, experimentPlan.name, experimentFile.name) }
    experiment_file = COPY_FILE.out.file
}

output {
    run_database {
        mode 'copy'
        path { db, experimentName, experimentFileName -> db >> "${experimentFileName}/runs_${experimentName}.sqlite" }
    }
    experiment_file {
        mode 'copy'
        path { file -> file >> "${file.name}/${file.name}" }
    }
}
