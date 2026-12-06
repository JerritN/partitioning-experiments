include { GRAPH_STAGE } from '../subworkflows/graph_stage.nf'
include { BUILD_STAGE as BUILD_FILTER; BUILD_STAGE as BUILD_PARTITIONER } from '../subworkflows/build_stage.nf'
include { REGION_FILTER_STAGE } from '../subworkflows/region_filter_stage.nf'
include { MT_KAHYPAR_STAGE } from '../subworkflows/mt_kahypar_stage.nf'
include { GUIDED_PARTITION_TABLE } from '../subworkflows/guided_partition_table.nf'
include { EXPERIMENT_TABLE } from '../subworkflows/experiment_table.nf'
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

def databaseIds(stage) {
    stage.runs.withIndex().collectEntries { run, i -> [(run.key): i + 1] }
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

    GRAPH_STAGE(plan[graph], file(params.graph_dir))
    BUILD_FILTER(plan[filterBuild], params.repository, params.region_filter, params.build_threads)
    BUILD_PARTITIONER(plan[partitionBuild], params.repository, params.mt_kahypar, params.build_threads)
    def sources = [(graph): GRAPH_STAGE.out.graph, (filterBuild): BUILD_FILTER.out.binary,
        (partitionBuild): BUILD_PARTITIONER.out.binary]

    def filterIds = databaseIds(plan[filter])
    REGION_FILTER_STAGE(plan[filter].requestsFrom(sources), filterIds)
    def partitions = plan[partition].requestsFrom(sources + [(filter): REGION_FILTER_STAGE.out.edges])
    MT_KAHYPAR_STAGE(partitions)
    GUIDED_PARTITION_TABLE(partitions, MT_KAHYPAR_STAGE.out.partition, MT_KAHYPAR_STAGE.out.rows,
        filterIds, databaseIds(plan[partition]))

    EXPERIMENT_TABLE(inputs.name, experimentFile)
    WRITE_SQLITE_DATABASE(EXPERIMENT_TABLE.out.table.mix(GRAPH_STAGE.out.table, REGION_FILTER_STAGE.out.table,
        GUIDED_PARTITION_TABLE.out.table).toList())

    publish:
    run_database = WRITE_SQLITE_DATABASE.out.database.map { db -> tuple(db, inputs.name) }
}

output {
    run_database {
        mode 'copy'
        path { db, experimentName -> db >> "runs_${experimentName}.sqlite" }
    }
}
