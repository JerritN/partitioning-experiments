include { GRAPH_STAGE } from '../subworkflows/graph_stage.nf'
include { BUILD_STAGE as BUILD_FILTER; BUILD_STAGE as BUILD_PARTITIONER } from '../subworkflows/build_stage.nf'
include { REGION_FILTER_STAGE } from '../subworkflows/region_filter_stage.nf'
include { MT_KAHYPAR_STAGE } from '../subworkflows/mt_kahypar_stage.nf'
include { SPLIT_EDGES_BY_PARTITION } from '../modules/split_edges_by_partition.nf'
include { LOAD_SQLITE_DATABASE } from '../modules/load_sqlite_database.nf'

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
    def experimentFile = file("${params.project_path}/experiments/${params.experiment}", checkIfExists: true)
    def inputs = experiment.dag.ExperimentInputs.read(experimentFile)
    def builder = new experiment.dag.ExperimentBuilder(inputs)
    def graph = builder.stage('graph', inputs.stage('graph'))
    def filter = builder.stage('filter', inputs.stage('filter'))
    def partition = builder.stage('partition', inputs.stage('partition'))
    def filterBuild = builder.stage('build_filter', [revision: params.region_filter_revision] + inputs.stages.getOrDefault('build_filter', [:]))
    def partitionBuild = builder.stage('build_partitioner',
        [revision: params.mt_kahypar_revision] + inputs.stages.getOrDefault('build_partitioner', [:]))

    builder.bind(filter, graph: graph, executable: filterBuild)
    builder.bind(partition, graph: graph, edges: filter, executable: partitionBuild)
    def plan = builder.compile()

    GRAPH_STAGE(plan[graph].requestsWith(), file(params.graph_dir))
    BUILD_FILTER(plan[filterBuild].requestsWith(), params.repository, params.region_filter, params.build_threads)
    BUILD_PARTITIONER(plan[partitionBuild].requestsWith(), params.repository, params.mt_kahypar, params.build_threads)
    def sources = [(graph): GRAPH_STAGE.out.graph, (filterBuild): BUILD_FILTER.out.binary,
        (partitionBuild): BUILD_PARTITIONER.out.binary]

    REGION_FILTER_STAGE(plan[filter].requestsFrom(sources))
    def partitions = plan[partition].requestsFrom(sources + [(filter): REGION_FILTER_STAGE.out.edges])
    MT_KAHYPAR_STAGE(partitions)
    def edges = partitions.map { run, values -> tuple(run.key, values.edges[0]) }
    SPLIT_EDGES_BY_PARTITION(MT_KAHYPAR_STAGE.out.partition.join(edges, failOnDuplicate: true, failOnMismatch: true))
    def partitionRows = MT_KAHYPAR_STAGE.out.rows
        .join(SPLIT_EDGES_BY_PARTITION.out.between, failOnDuplicate: true, failOnMismatch: true)
        .map { key, fields, cut ->
            tuple(key, util.SqlPlotResult.mergeFields(fields, [natural_edges_cut: util.FileUtils.countRows(cut)]))
        }

    def db = new database.ExperimentDatabase([execution_uid: workflow.sessionId.toString(), name: inputs.name,
        source_filename: experimentFile.name, definition_yaml: experimentFile.getText('UTF-8')])
    db.stage('graphs', plan[graph], GRAPH_STAGE.out.rows, [:], [path: 'TEXT', node_count: 'INTEGER', edge_count: 'INTEGER'])
    def revisions = [requested_revision: 'TEXT', commit_sha: 'TEXT']
    db.stage('region_filter_builds', plan[filterBuild], BUILD_FILTER.out.rows, [:], revisions)
    db.stage('mt_kahypar_builds', plan[partitionBuild], BUILD_PARTITIONER.out.rows, [:], revisions)
    db.stage('region_filter_runs', plan[filter], REGION_FILTER_STAGE.out.rows,
        [graph: 'graph_id', executable: 'build_id'], [region_filter_k: 'INTEGER', region_filter_u: 'INTEGER',
        total_natural_edges: 'INTEGER', region_filter_options: 'TEXT'])
    db.stage('mt_kahypar_runs', plan[partition], partitionRows,
        [graph: 'graph_id', executable: 'build_id', edges: 'filter_run_id'],
        [cut: 'INTEGER', natural_edges_cut: 'INTEGER', mt_kahypar_options: 'TEXT'])
    def databaseFiles = db.compile()
    LOAD_SQLITE_DATABASE(databaseFiles.schema, databaseFiles.tables)

    publish:
    run_database = LOAD_SQLITE_DATABASE.out.database.map { file -> tuple(file, inputs.name) }
}

output {
    run_database {
        mode 'copy'
        path { db, experimentName -> db >> "runs_${experimentName}.sqlite" }
    }
}
