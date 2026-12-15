include { graphFiles; toolFiles; resultTable; graphTable; buildTable; partitionOptions; partitionTable } from './lib/benchmark.nf'
include { MT_KAHYPAR } from '../modules/mt_kahypar.nf'
include { WRITE_DATABASE } from '../subworkflows/write_database.nf'
include { SPLIT_EDGES_BY_PARTITION } from '../modules/split_edges_by_partition.nf'
include { VORONOI_REGIONS_GENERATOR } from '../modules/voronoi_regions_generator.nf'
include { NATURAL_EDGES_FROM_REGIONS } from '../modules/natural_edges_from_regions.nf'
include { BUILD_TOOLS } from '../subworkflows/build/build_tools.nf'

params {
    experiment: String
    repository: String = "${params.repository_dir}/mt-kahypar"
    graph_dir: String
    build_threads: Integer
}

workflow {
    main:
    def experimentFile = experiment.ExperimentFile.resolve(params.experiment, launchDir, projectDir.resolve('../experiments').normalize())
    def spec = experiment.ExperimentParameters.read(experimentFile)
    def graphs = graphFiles(spec, params.graph_dir)

    def builds = spec.parameters('build', defaults: params.sources.mt_kahypar,
        overrides: [repository: params.repository, threads: params.build_threads])
        .withColumn('build.targets') { row -> ['mt_kahypar', 'natural_edges', 'voronoi_regions'] }
    BUILD_TOOLS(builds.tuples('build.params', 'build.targets'))
    def tools = toolFiles(builds, BUILD_TOOLS.out.executables)

    def regionInput = graphs.join(tools.fix(tool: 'voronoi_regions'))
        .join(spec.parameters('regions'))
        .withColumn('regions.options') { row -> row['regions.params'].options }
    VORONOI_REGIONS_GENERATOR(regionInput.tuples('build.executable', 'graph.file', 'regions.options'))
    def regions = regionInput.drop('build.executable')
        .extend('regions.partition': VORONOI_REGIONS_GENERATOR.out.partition)

    def edgeInput = regions.join(tools.fix(tool: 'natural_edges'))
        .join(spec.parameters('edges', defaults: [options: [:]]))
        .withColumn('edges.options') { row -> row['edges.params'].options }
    NATURAL_EDGES_FROM_REGIONS(edgeInput.tuples('build.executable', 'graph.file', 'regions.partition', 'edges.options'))
    def edges = edgeInput.drop('build.executable').extend('edges.file': NATURAL_EDGES_FROM_REGIONS.out.edges)

    def partitionInput = edges.join(tools.fix(tool: 'mt_kahypar'))
        .join(spec.parameters('partition'))
        .withColumn('partition.options') { row -> partitionOptions(row['partition.params'].options, true) }
    MT_KAHYPAR(partitionInput.rows.map { row ->
        tuple(row.key, row['build.executable'], row['graph.file'], [], row['edges.file'], row['partition.options'])
    })
    def completed = partitionInput.extend('partition.result': MT_KAHYPAR.out.result,
        'partition.file': MT_KAHYPAR.out.partition)
    SPLIT_EDGES_BY_PARTITION(completed.tuples('partition.file', 'edges.file'))
    def partitions = completed.extend('partition.cut_edges': SPLIT_EDGES_BY_PARTITION.out.between)

    def session = workflow.sessionId.toString()
    def experimentFields = [execution_uid: session, name: spec.name, source_filename: experimentFile.name,
        definition_yaml: experimentFile.getText('UTF-8')]
    def experimentTable = new database.Table(name: 'experiments')
    experimentTable.addRow(session, [:], experimentFields)

    def regionTable = resultTable('voronoi_runs', regions, [
        graph_id: ['graphs', graphs], build_id: ['builds', builds]
    ]) { row ->
        def opts = row['regions.options']
        [regions: opts.regions, seed: opts.seed, lloyd_iterations: opts.lloyd_iterations,
            options: util.SqlPlotResult.sortedJson(opts)]
    }
    def edgeTable = resultTable('natural_edge_runs', edges, [
        graph_id: ['graphs', graphs], build_id: ['builds', builds], region_run_id: ['voronoi_runs', regions]
    ]) { row ->
        def opts = row['edges.options']
        [terminal_fraction: opts.terminal_fraction, margin: opts.margin,
            options: util.SqlPlotResult.sortedJson(opts), total_natural_edges: util.FileUtils.countRows(row['edges.file'])]
    }
    def runs = partitionTable(partitions, [
        graph_id: ['graphs', graphs],
        build_id: ['builds', builds],
        edge_run_id: ['natural_edge_runs', edges]
    ])

    WRITE_DATABASE(channel.value(experimentTable).mix(
        graphTable(graphs),
        buildTable('builds', builds, BUILD_TOOLS.out.builds),
        regionTable,
        edgeTable,
        runs
    ))

    publish:
    run_database = WRITE_DATABASE.out.database.map { file -> tuple(file, spec.name) }
}

output {
    run_database {
        mode 'copy'
        path { db, experimentName -> db >> "runs_${experimentName}.sqlite" }
    }
}
