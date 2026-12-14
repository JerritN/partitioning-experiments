include { VORONOI_REGIONS_STAGE } from '../subworkflows/stages/voronoi_regions_stage.nf'
include { NATURAL_EDGES_STAGE } from '../subworkflows/stages/natural_edges_stage.nf'
include { GRAPH_STAGE } from '../subworkflows/stages/graph_stage.nf'
include { BUILD_STAGE } from '../subworkflows/stages/build_stage.nf'
include { MT_KAHYPAR_STAGE } from '../subworkflows/stages/mt_kahypar_stage.nf'
include { WRITE_DATABASE } from '../subworkflows/write_database.nf'

params {
    experiment: String
    repository: String = "${params.repository_dir}/mt-kahypar"
    graph_dir: String
    build_threads: Integer
}

workflow {
    main:
    def experimentFile = experiment.ExperimentFile.resolve(params.experiment, launchDir, projectDir.resolve('../experiments').normalize())
    def parameters = experiment.ExperimentParameters.read(experimentFile)
    def builder = new experiment.ExperimentBuilder(parameters)
    def build = builder.stage('build', defaults: params.sources.mt_kahypar,
        overrides: [repository: params.repository, threads: params.build_threads])
    def graph = builder.stage('graph', overrides: [directory: params.graph_dir])
    def regions = builder.stage('regions')
    def edges = builder.stage('edges')
    def partition = builder.stage('partition')

    builder.bind(regions, graph: graph.out.graph,
        executable: build.out.executables.select('voronoi_regions'))
    builder.bind(edges, graph: graph.out.graph, partition: regions.out.partition,
        executable: build.out.executables.select('natural_edges'))
    builder.bind(partition, graph: graph.out.graph, edges: edges.out.edges,
        executable: build.out.executables.select('mt_kahypar'))

    def experiment = builder.compile()
    BUILD_STAGE(experiment.requests(build))
    experiment.register(build, BUILD_STAGE.out)
    GRAPH_STAGE(experiment.requests(graph))
    experiment.register(graph, GRAPH_STAGE.out)
    VORONOI_REGIONS_STAGE(experiment.requests(regions))
    experiment.register(regions, VORONOI_REGIONS_STAGE.out)
    NATURAL_EDGES_STAGE(experiment.requests(edges))
    experiment.register(edges, NATURAL_EDGES_STAGE.out)
    MT_KAHYPAR_STAGE(experiment.requests(partition))
    experiment.register(partition, MT_KAHYPAR_STAGE.out)

    def session = workflow.sessionId.toString()
    def experimentFields = [execution_uid: session, name: parameters.name, source_filename: experimentFile.name,
        definition_yaml: experimentFile.getText('UTF-8')]
    def experimentTable = new database.Table(name: 'experiments')
    experimentTable.addRow(session, [:], experimentFields)

    def graphs = new database.Table(name: 'graphs', identity: graph)
    def builds = new database.Table(name: 'builds', identity: build)
    def regionRuns = new database.Table(name: 'voronoi_runs', identity: regions)
        .references('graph_id', graph, from: 'graph')
        .references('build_id', build, from: 'executable')
    def edgeRuns = new database.Table(name: 'natural_edge_runs', identity: edges)
        .references('graph_id', graph, from: 'graph')
        .references('build_id', build, from: 'executable')
        .references('region_run_id', regions, from: 'partition')
    def partitionRuns = new database.Table(name: 'mt_kahypar_runs', identity: partition)
        .references('graph_id', graph, from: 'graph')
        .references('build_id', build, from: 'executable')
        .references('edge_run_id', edges, from: 'edges')

    WRITE_DATABASE(channel.value(experimentTable).mix(
        graphs.collectRows(GRAPH_STAGE.out.rows),
        builds.collectRows(BUILD_STAGE.out.rows),
        regionRuns.collectRows(VORONOI_REGIONS_STAGE.out.rows),
        edgeRuns.collectRows(NATURAL_EDGES_STAGE.out.rows),
        partitionRuns.collectRows(MT_KAHYPAR_STAGE.out.rows)
    ))

    publish:
    run_database = WRITE_DATABASE.out.database.map { file -> tuple(file, parameters.name) }
}

output {
    run_database {
        mode 'copy'
        path { db, experimentName -> db >> "runs_${experimentName}.sqlite" }
    }
}
