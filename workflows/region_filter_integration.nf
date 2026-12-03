include { BUILD_PARTITIONING_TOOLS } from '../subworkflows/build_partitioning_tools.nf'
include { REGION_FILTER } from '../modules/region_filter.nf'
include { TAKE_COLUMNS } from '../modules/take_columns.nf'
include { MT_KAHYPAR } from '../modules/mt_kahypar.nf'
include { MEASURE_NATURAL_EDGE_CUTS } from '../subworkflows/measure_natural_edge_cuts.nf'
include { IMPORT_SQLPLOT_RESULTS } from '../modules/import_sqlplot_results.nf'

params {
    experiment: String
    repository: String = "${params.repository_dir}/mt-kahypar"
    graph_dir: String
    project_path: String
    build_threads: Integer
    region_filter_revision: String
    mt_kahypar_revision: String
}

def plannedResultFields(plan, key, options) {
    def (graphStage, filterStage, partitionStage) = plan.stages
    def run = partitionStage.runForKey(key)
    def filter = filterStage.runForKey(run.parentKey)
    def graph = graphStage.runForKey(filter.parentKey)
    def filterOptions = filter.inputs.getOrDefault('options', [:])
    def fields = [
        experiment_name: plan.name,
        graph_id: graph.inputs.path,
        rating_policy: options.c_rating_edge_metadata,
        dimension_choices: util.SqlPlotResult.sortedJson(run.choices),
        region_filter_options: util.SqlPlotResult.sortedJson(filterOptions),
        mt_kahypar_options: util.SqlPlotResult.sortedJson(options)
    ]
    if (filterOptions.k != null) fields.region_filter_k = filterOptions.k
    if (filterOptions.U != null) fields.region_filter_u = filterOptions.U
    return fields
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

    def records = MT_KAHYPAR.out.result
        .join(MEASURE_NATURAL_EDGE_CUTS.out.measurements, failOnDuplicate: true, failOnMismatch: true)
        .combine(BUILD_PARTITIONING_TOOLS.out.revisions)
        .map { key, result, measurements, revisions ->
            def fields = plannedResultFields(experimentPlan, key, optionsByRun[key])
            fields.region_filter_commit = revisions.region_filter
            fields.mt_kahypar_commit = revisions.mt_kahypar
            util.SqlPlotResult.withFields(result.text, fields + measurements)
        }.collectFile(name: 'runs.result', newLine: true, sort: true)
    IMPORT_SQLPLOT_RESULTS(records, 'runs')

    publish:
    run_database = IMPORT_SQLPLOT_RESULTS.out.database
}

output {
    run_database {
        mode 'copy'
    }
}
