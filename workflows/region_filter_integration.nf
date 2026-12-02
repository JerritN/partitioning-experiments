include { BUILD_PARTITIONING_TOOLS } from '../subworkflows/build_partitioning_tools.nf'
include { REGION_FILTER } from '../modules/region_filter.nf'
include { TAKE_COLUMNS } from '../modules/take_columns.nf'
include { MT_KAHYPAR } from '../modules/mt_kahypar.nf'
include { SPLIT_EDGES_BY_PARTITION } from '../modules/split_edges_by_partition.nf'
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
    def graphs = channel.fromList(graphStage.runs).map { run ->
        def name = run.inputs.path
        def path = graphDir.resolve(name).normalize()
        assert name.trim() && path.isFile() : "Missing graph for ${run.choices}: ${path}"
        tuple(run.key, [id: name, file: path])
    }

    BUILD_PARTITIONING_TOOLS(params.repository, params.build_threads, [
        region_filter: params.region_filter + [revision: params.region_filter_revision],
        mt_kahypar: params.mt_kahypar + [revision: params.mt_kahypar_revision]
    ])

    def filters = filterStage.withParentOutput(graphs)
        .combine(BUILD_PARTITIONING_TOOLS.out.region_filter)
        .map { run, graph, commit, binary ->
            tuple(run.key, graph, run.inputs.getOrDefault('options', [:]), commit, binary)
        }
    REGION_FILTER(filters.map { key, graph, options, _commit, binary ->
        tuple(key, binary, graph.file, options)
    })
    TAKE_COLUMNS(REGION_FILTER.out.cut_edges, [1, 2])

    def filteredGraphs = filters.map { key, graph, options, commit, _binary -> tuple(key, graph, options, commit) }
        .join(TAKE_COLUMNS.out.output, failOnDuplicate: true, failOnMismatch: true)
        .map { key, graph, options, commit, edges ->
            tuple(key, [graph: graph, options: options, commit: commit, edges: edges, total: util.FileUtils.countRows(edges)])
        }

    def defaults = [file_format: 'metis', edge_metadata_type: 'natural_edge', c_rating_edge_metadata: 'ignore']
    def partitions = partitionStage.withParentOutput(filteredGraphs)
        .combine(BUILD_PARTITIONING_TOOLS.out.mt_kahypar)
        .map { run, filtered, commit, binary ->
            def options = defaults + run.inputs.getOrDefault('options', [:])
            assert options.file_format == 'metis' && options.edge_metadata_type == 'natural_edge' :
                "Expected METIS input with natural-edge metadata for ${run.choices}"
            tuple(run, filtered, options, commit, binary)
        }
    MT_KAHYPAR(partitions.map { run, filtered, options, _commit, binary ->
        tuple(run.key, binary, filtered.graph.file, [], filtered.edges, options)
    })

    def edges = partitions.map { run, filtered, _options, _commit, _binary -> tuple(run.key, filtered.edges) }
    SPLIT_EDGES_BY_PARTITION(MT_KAHYPAR.out.partition.join(edges, failOnDuplicate: true, failOnMismatch: true))
    def cutCounts = SPLIT_EDGES_BY_PARTITION.out.between.map { key, cut -> tuple(key, util.FileUtils.countRows(cut)) }
    def metadata = partitions.map { run, filtered, options, commit, _binary ->
        def fields = [
            experiment_name: experimentPlan.name,
            graph_id: filtered.graph.id,
            rating_policy: options.c_rating_edge_metadata,
            dimension_choices: util.SqlPlotResult.sortedJson(run.choices),
            region_filter_options: util.SqlPlotResult.sortedJson(filtered.options),
            mt_kahypar_options: util.SqlPlotResult.sortedJson(options),
            region_filter_commit: filtered.commit,
            mt_kahypar_commit: commit,
            total_natural_edges: filtered.total
        ]
        if (filtered.options.k != null) fields.region_filter_k = filtered.options.k
        if (filtered.options.U != null) fields.region_filter_u = filtered.options.U
        tuple(run.key, fields)
    }
    def records = MT_KAHYPAR.out.result
        .join(metadata, failOnDuplicate: true, failOnMismatch: true)
        .join(cutCounts, failOnDuplicate: true, failOnMismatch: true)
        .map { _key, result, fields, cut ->
            util.SqlPlotResult.withFields(result.text, fields + [natural_edges_cut: cut])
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
