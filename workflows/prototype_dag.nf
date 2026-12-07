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

// Adapt planned runs to ordinary table rows. Each role names the producer of a reference field.
def stageTable(stage, measurements, tableNames, Map links = [:]) {
    def targets = links.collectEntries { role, column -> [(column): tableNames[stage.producers[role]]] }
    def planned = channel.fromList(stage.runs).map { run ->
        def fields = links.collectEntries { role, column -> [(column): run.dependencies[role]] }
        tuple(run.key, fields + [dimension_choices: util.SqlPlotResult.sortedJson(run.choices)])
    }
    def rows = measurements.join(planned, failOnMismatch: true, failOnDuplicate: true).map { key, facts, fields ->
        tuple(key, util.SqlPlotResult.mergeFields(facts, fields))
    }
    return new database.Table(rows, targets)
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

    def names = [(graph): 'graphs', (filterBuild): 'region_filter_builds', (partitionBuild): 'mt_kahypar_builds',
        (filter): 'region_filter_runs', (partition): 'mt_kahypar_runs']
    def db = new database.DatabaseBuilder()
    def execution = workflow.sessionId.toString()
    def experimentFields = [execution_uid: execution, name: inputs.name, source_filename: experimentFile.name,
        definition_yaml: experimentFile.getText('UTF-8')]
    db.table('experiments', new database.Table(channel.of(tuple(execution, experimentFields))))
    db.table(names[graph], stageTable(plan[graph], GRAPH_STAGE.out.rows, names))
    db.table(names[filterBuild], stageTable(plan[filterBuild], BUILD_FILTER.out.rows, names))
    db.table(names[partitionBuild], stageTable(plan[partitionBuild], BUILD_PARTITIONER.out.rows, names))
    db.table(names[filter], stageTable(plan[filter], REGION_FILTER_STAGE.out.rows, names,
        [graph: 'graph_id', executable: 'build_id']))
    db.table(names[partition], stageTable(plan[partition], partitionRows, names,
        [graph: 'graph_id', executable: 'build_id', edges: 'filter_run_id']))
    def databaseFiles = db.build()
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
