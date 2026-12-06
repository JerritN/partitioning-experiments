include { BUILD_CMAKE_FROM_GIT as BUILD_FILTER } from '../subworkflows/build_cmake_from_git.nf'
include { BUILD_CMAKE_FROM_GIT as BUILD_PARTITIONER } from '../subworkflows/build_cmake_from_git.nf'
include { REGION_FILTER } from '../modules/region_filter.nf'
include { TAKE_COLUMNS } from '../modules/take_columns.nf'
include { MT_KAHYPAR } from '../modules/mt_kahypar.nf'

params {
    experiment: String
    repository: String = "${params.repository_dir}/mt-kahypar"
    graph_dir: String
    project_path: String
    build_threads: Integer
    region_filter_revision: String
    mt_kahypar_revision: String
}

def buildRequests(stage, repository, tool, threads) {
    def options = [preset: tool.cmake_preset, target: tool.target, binary: tool.binary, threads: threads]
    if (tool.definitions != null) options.definitions = tool.definitions
    return stage.requestsWith().map { run, values ->
        tuple(run.key, repository, run.inputs.revision, options)
    }
}

workflow {
    main:
    def inputs = experiment.dag.ExperimentInputs.read(file("${params.project_path}/experiments/${params.experiment}", checkIfExists: true))
    def builder = new experiment.dag.ExperimentBuilder(inputs)
    def graph = builder.stage('graph', inputs.stage('graph'))
    def filter = builder.stage('filter', inputs.stage('filter'))
    def partition = builder.stage('partition', inputs.stage('partition'))
    def filterBuild = builder.stage('build_filter', [revision: params.region_filter_revision])
    def partitionBuild = builder.stage('build_partitioner',
        [revision: params.mt_kahypar_revision] + inputs.stages.getOrDefault('build_partitioner', [:]))

    builder.bind(filter, graph: graph, executable: filterBuild)
    builder.bind(partition, graph: graph, edges: filter, executable: partitionBuild)
    def plan = builder.compile()

    BUILD_FILTER(buildRequests(plan[filterBuild], params.repository, params.region_filter, params.build_threads))
    BUILD_PARTITIONER(buildRequests(plan[partitionBuild], params.repository, params.mt_kahypar, params.build_threads))
    def graphs = plan[graph].requestsWith().map { run, values ->
        tuple(run.key, file("${params.graph_dir}/${run.inputs.path}", checkIfExists: true))
    }
    def sources = [(graph): graphs, (filterBuild): BUILD_FILTER.out.binary, (partitionBuild): BUILD_PARTITIONER.out.binary]
    def filterRequests = plan[filter].requestsFrom(sources)
    REGION_FILTER(filterRequests.map { run, values ->
        tuple(run.key, values.executable[1], values.graph[0], run.inputs.getOrDefault('options', [:]))
    })
    TAKE_COLUMNS(REGION_FILTER.out.cut_edges, [1, 2])

    def partitionRequests = plan[partition].requestsFrom(sources + [(filter): TAKE_COLUMNS.out.output])
    MT_KAHYPAR(partitionRequests.map { run, values ->
        def options = [file_format: 'metis', edge_metadata_type: 'natural_edge', c_rating_edge_metadata: 'ignore'] + run.inputs.options
        tuple(run.key, values.executable[1], values.graph[0], [], values.edges[0], options)
    })
    def records = partitionRequests.map { run, values -> tuple(run.key, run, values.executable[0]) }
        .join(MT_KAHYPAR.out.result, failOnDuplicate: true, failOnMismatch: true)
        .map { key, run, commit, result ->
            groovy.json.JsonOutput.toJson([choices: run.choices, dependencies: run.dependencies,
                mt_kahypar_commit: commit, result: util.SqlPlotResult.parse(result.text)])
        }.collectFile(name: 'partition-results.jsonl', newLine: true, sort: true)

    publish:
    results = records
}

output {
    results { mode 'copy' }
}
