include { resolveGraphInput; readToolOptions; sortedJson } from '../subworkflows/benchmark_inputs.nf'
include { BUILD_PARTITIONING_TOOLS } from '../subworkflows/build_partitioning_tools.nf'
include { BENCHMARK_PARTITIONS } from '../subworkflows/benchmark_partitions.nf'

params {
    experiment: String
    repository: String = "${params.repository_dir}/mt-kahypar"
    graph_dir: String
    project_path: String
    build_threads: Integer
    region_filter_revision: String
    mt_kahypar_revision: String
}

def preparePartitionerOptions(run, stageLabel) {
    def defaults = [file_format: 'metis', edge_metadata_type: 'natural_edge', c_rating_edge_metadata: 'ignore']
    def options = defaults + readToolOptions(run, stageLabel)
    util.Assertions.assertThat(options.file_format == 'metis' && options.edge_metadata_type == 'natural_edge', "${stageLabel} receives a METIS graph and natural-edge metadata for ${run.choices}")
    return options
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

    // Validate resolved named inputs while adapting them to process requests, before starting builds.
    def graphs = graphStage.runs.collectEntries { run ->
        [(run.key): resolveGraphInput(run, graphDir, graphStage.id)]
    }
    def filterOptions = filterStage.runs.collectEntries { run ->
        [(run.key): readToolOptions(run, filterStage.id)]
    }
    def partitionOptions = partitionStage.runs.collectEntries { run ->
        [(run.key): preparePartitionerOptions(run, partitionStage.id)]
    }
    def filterRunByKey = filterStage.runs.collectEntries { run -> [(run.key): run] }

    BUILD_PARTITIONING_TOOLS(params.repository, params.build_threads, [
        region_filter: params.region_filter + [revision: params.region_filter_revision],
        mt_kahypar: params.mt_kahypar + [revision: params.mt_kahypar_revision]
    ])

    def filterRequests = channel.fromList(filterStage.runs).map { run ->
        tuple(run.key, graphs[run.parentKey].file, filterOptions[run.key])
    }
    def partitionRunChannel = channel.fromList(partitionStage.runs)
    def partitionRequests = partitionRunChannel.map { run -> tuple(run.key, run.parentKey, partitionOptions[run.key]) }
    def metadata = partitionRunChannel.map { run ->
        def filter = filterRunByKey[run.parentKey]
        def filterOpts = filterOptions[filter.key]
        def partitionOpts = partitionOptions[run.key]
        def fields = [
            experiment_name: experimentPlan.name,
            graph_id: graphs[filter.parentKey].id,
            rating_policy: partitionOpts.c_rating_edge_metadata,
            dimension_choices: sortedJson(run.choices),
            region_filter_options: sortedJson(filterOpts),
            mt_kahypar_options: sortedJson(partitionOpts)
        ]
        if (filterOpts.k != null) fields.region_filter_k = filterOpts.k
        if (filterOpts.U != null) fields.region_filter_u = filterOpts.U
        tuple(run.key, fields)
    }
    BENCHMARK_PARTITIONS(filterRequests, partitionRequests, metadata,
        BUILD_PARTITIONING_TOOLS.out.region_filter, BUILD_PARTITIONING_TOOLS.out.mt_kahypar)

    publish:
    run_database = BENCHMARK_PARTITIONS.out.database
}

output {
    run_database {
        mode 'copy'
    }
}
