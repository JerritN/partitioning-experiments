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
    def document = experiment.ExperimentFile.read(experimentFile)
    def definition = experiment.ExperimentParser.parse(document)
    def experimentPlan = experiment.ExperimentPlanner.plan(definition)
    experimentPlan.verifyStageSequence(['metis_graph', 'region_filter', 'mt_kahypar'])
    def (graphStage, filterStage, partitionStage) = experimentPlan.stages
    def graphDir = file(params.graph_dir)

    graphStage.checkInputs(required: [path: String])
    filterStage.checkInputs(optional: [options: Map])
    partitionStage.checkInputs(optional: [options: Map])
    def graphFiles = graphStage.runs.collectEntries { run ->
        def name = run.inputs.path
        def path = graphDir.resolve(name).normalize()
        assert name.trim() && path.isFile() : "Missing graph for ${run.choices}: ${path}"
        [(run.key): path]
    }
    def graphs = channel.fromList(graphFiles.collect { key, path -> tuple(key, path) })
    def defaults = [file_format: 'metis', edge_metadata_type: 'natural_edge', c_rating_edge_metadata: 'ignore']
    def optionsByRun = partitionStage.runs.collectEntries { run ->
        def options = defaults + run.inputs.getOrDefault('options', [:])
        assert options.file_format == 'metis' && options.edge_metadata_type == 'natural_edge' :
            "Expected METIS input with natural-edge metadata for ${run.choices}"
        [(run.key): options]
    }

    BUILD_PARTITIONING_TOOLS(params.repository, params.build_threads, [
        region_filter: params.region_filter + [revision: params.region_filter_revision],
        mt_kahypar: params.mt_kahypar + [revision: params.mt_kahypar_revision]
    ])

    def filterInputs = filterStage.withParentOutput(graphs)
        .combine(BUILD_PARTITIONING_TOOLS.out.region_filter)
        .map { run, graph, _commit, binary -> tuple(run.key, binary, graph, run.inputs.getOrDefault('options', [:])) }
    REGION_FILTER(filterInputs)
    TAKE_COLUMNS(REGION_FILTER.out.cut_edges, [1, 2])

    def naturalEdges = TAKE_COLUMNS.out.output
    def partitionInputs = partitionStage.withParentOutput(naturalEdges)
        .combine(BUILD_PARTITIONING_TOOLS.out.mt_kahypar)
        .map { run, edges, _commit, binary ->
            def filter = filterStage.runForKey(run.parentKey)
            tuple(run.key, binary, graphFiles[filter.parentKey], [], edges, optionsByRun[run.key])
        }
    MT_KAHYPAR(partitionInputs)

    def partitionKeysByFilter = partitionStage.runs.groupBy { it.parentKey }
        .collectEntries { key, runs -> [(key): runs.collect { it.key }] }
    MEASURE_NATURAL_EDGE_CUTS(naturalEdges, MT_KAHYPAR.out.partition, partitionKeysByFilter)

    // IDs follow plan order and only identify runs inside this database.
    def filterIds = filterStage.runs.withIndex().collectEntries { run, i -> [(run.key): i + 1] }
    def partitionIds = partitionStage.runs.withIndex().collectEntries { run, i -> [(run.key): i + 1] }

    def filters = MEASURE_NATURAL_EDGE_CUTS.out.total_edges
        .combine(BUILD_PARTITIONING_TOOLS.out.region_filter)
        .map { key, total, commit, _binary ->
            def run = filterStage.runForKey(key)
            def options = run.inputs.getOrDefault('options', [:])
            def row = [
                filter_run_id: filterIds[key], experiment_name: experimentPlan.name,
                graph_id: graphStage.runForKey(run.parentKey).inputs.path,
                dimension_choices: util.SqlPlotResult.sortedJson(run.choices),
                region_filter_options: util.SqlPlotResult.sortedJson(options),
                region_filter_k: options.k, region_filter_u: options.U,
                region_filter_commit: commit, total_natural_edges: total
            ]
            groovy.json.JsonOutput.toJson(row)
        }.collectFile(name: 'filter_runs.jsonl', newLine: true, sort: true)

    def partitions = MT_KAHYPAR.out.result
        .join(MEASURE_NATURAL_EDGE_CUTS.out.cut_edges, failOnDuplicate: true, failOnMismatch: true)
        .combine(BUILD_PARTITIONING_TOOLS.out.mt_kahypar)
        .map { key, result, cut, commit, _binary ->
            def run = partitionStage.runForKey(key)
            def filter = filterStage.runForKey(run.parentKey)
            def options = optionsByRun[key]
            def row = util.SqlPlotResult.mergeFields(util.SqlPlotResult.parse(result.text), [
                partition_run_id: partitionIds[key], filter_run_id: filterIds[filter.key],
                graph_id: graphStage.runForKey(filter.parentKey).inputs.path,
                experiment_name: experimentPlan.name, dimension_choices: util.SqlPlotResult.sortedJson(run.choices),
                mt_kahypar_options: util.SqlPlotResult.sortedJson(options), mt_kahypar_commit: commit,
                rating_policy: options.c_rating_edge_metadata, natural_edges_cut: cut
            ])
            groovy.json.JsonOutput.toJson(row)
        }.collectFile(name: 'partition_runs.jsonl', newLine: true, sort: true)
    WRITE_SQLITE_DATABASE(filters.mix(partitions).toList())

    publish:
    run_database = WRITE_SQLITE_DATABASE.out.database
}

output {
    run_database {
        mode 'copy'
        path { db -> db >> 'runs.sqlite' }
    }
}
