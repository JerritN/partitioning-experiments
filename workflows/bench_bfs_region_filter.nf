include { graphFiles; toolFiles; resultTable; graphTable; buildTable; partitionOptions; partitionTable; singleBuild } from './lib/benchmark.nf'
include { MT_KAHYPAR } from '../modules/mt_kahypar.nf'
include { WRITE_DATABASE } from '../subworkflows/write_database.nf'
include { SPLIT_EDGES_BY_PARTITION } from '../modules/split_edges_by_partition.nf'
include { REGION_FILTER } from '../modules/region_filter.nf'
include { TAKE_COLUMNS } from '../modules/take_columns.nf'
include { EXTRACT_BFS } from '../modules/extract_bfs.nf'
include { BUILD_TOOLS as BUILD_PARTITIONER; BUILD_TOOLS as BUILD_FILTER } from '../subworkflows/build/build_tools.nf'

params {
    experiment: String
    repository: String = "${params.repository_dir}/mt-kahypar"
    graph_dir: String
    build_threads: Integer
    region_filter_revision: String
    mt_kahypar_revision: String
}

workflow {
    main:
    def experimentFile = experiment.ExperimentFile.resolve(params.experiment, launchDir, projectDir.resolve('../experiments').normalize())
    def spec = experiment.ExperimentParameters.read(experimentFile)
    def graphs = graphFiles(spec, params.graph_dir)

    def builds = singleBuild(spec, 'build_partitioner', params.repository, params.build_threads,
        params.mt_kahypar_revision, 'mt_kahypar', params.mt_kahypar)
    BUILD_PARTITIONER(builds.tuples('build.params', 'build.targets'))
    def tools = toolFiles(builds, BUILD_PARTITIONER.out.executables)

    def extractInput = graphs.join(spec.parameters('extract', defaults: [options: [:]]))
    EXTRACT_BFS(extractInput.rows.map { row ->
        def opts = row['extract.params']
        tuple(row.key, row['graph.file'], [], opts.target_weight, opts.options)
    })
    def extracts = extractInput.extend(
        'extract.file': EXTRACT_BFS.out.graph.map { key, _target, graph -> tuple(key, graph) },
        'extract.summary': EXTRACT_BFS.out.summary.map { key, _target, summary -> tuple(key, summary) }
    )

    def filterBuilds = singleBuild(spec, 'build_filter', params.repository, params.build_threads,
        params.region_filter_revision, 'region_filter', params.region_filter)
    BUILD_FILTER(filterBuilds.tuples('build.params', 'build.targets'))
    def filterTools = toolFiles(filterBuilds, BUILD_FILTER.out.executables)
    def filterInput = extracts.join(filterTools.fix(tool: 'region_filter'))
        .join(spec.parameters('filter', defaults: [options: [:]]))
        .withColumn('filter.options') { row -> row['filter.params'].options }
    REGION_FILTER(filterInput.tuples('build.executable', 'extract.file', 'filter.options'))
    TAKE_COLUMNS(REGION_FILTER.out.cut_edges, [1, 2])
    def edges = filterInput.drop('build.executable').extend('edges.file': TAKE_COLUMNS.out.output)

    def partitionInput = edges.join(tools.fix(tool: 'mt_kahypar'))
        .join(spec.parameters('partition'))
        .withColumn('partition.options') { row -> partitionOptions(row['partition.params'].options, true) }
    MT_KAHYPAR(partitionInput.rows.map { row ->
        tuple(row.key, row['build.executable'], row['extract.file'], [], row['edges.file'], row['partition.options'])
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

    def extractTable = resultTable('bfs_extractions', extracts, [graph_id: ['graphs', graphs]]) { row ->
        new groovy.json.JsonSlurper().parseText(row['extract.summary'].text)
    }
    def filterTable = resultTable('region_filter_runs', edges, [
        extraction_id: ['bfs_extractions', extracts], build_id: ['region_filter_builds', filterBuilds]
    ]) { row ->
        def opts = row['filter.options']
        [region_filter_options: util.SqlPlotResult.sortedJson(opts), region_filter_k: opts.k,
            region_filter_u: opts.U, total_natural_edges: util.FileUtils.countRows(row['edges.file'])]
    }
    def runs = partitionTable(partitions, [
        extraction_id: ['bfs_extractions', extracts],
        build_id: ['mt_kahypar_builds', builds],
        filter_run_id: ['region_filter_runs', edges]
    ])

    WRITE_DATABASE(channel.value(experimentTable).mix(
        graphTable(graphs),
        buildTable('mt_kahypar_builds', builds, BUILD_PARTITIONER.out.builds),
        extractTable,
        buildTable('region_filter_builds', filterBuilds, BUILD_FILTER.out.builds),
        filterTable,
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
