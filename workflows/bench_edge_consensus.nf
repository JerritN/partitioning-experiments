include { GRAPHS } from '../subworkflows/benchmark/graphs.nf'
include { BUILD } from '../subworkflows/benchmark/build.nf'
include { REGIONS } from '../subworkflows/benchmark/regions.nf'
include { EDGES } from '../subworkflows/benchmark/edges.nf'
include { PARTITION } from '../subworkflows/benchmark/partition.nf'
include { RESULTS } from '../subworkflows/benchmark/results.nf'
include { COUNT_EDGE_OCCURRENCES } from '../modules/count_edge_occurrences.nf'
include { FILTER_ROWS_BY_VALUE } from '../modules/filter_rows_by_value.nf'
include { TAKE_COLUMNS } from '../modules/take_columns.nf'

// A zero fraction selects the union. Several fractions may select the same integer count.
def occurrenceThresholds(size, fractions) {
    assert fractions instanceof List && fractions : 'Expected a nonempty selection.fractions list'
    return fractions.collect { fraction ->
        assert fraction instanceof Number && fraction >= 0 && fraction <= 1 : "Invalid fraction: ${fraction}"
        def count = new BigDecimal(fraction.toString()) * size
        Math.max(1, count.setScale(0, java.math.RoundingMode.CEILING).intValueExact())
    }.unique()
}

params {
    experiment: String
    repository: String = "${params.repository_dir}/mt-kahypar"
    graph_dir: String
    build_threads: Integer
}

workflow {
    main:
    def experimentFile = experiment.ExperimentFile.resolve(params.experiment, launchDir, projectDir.resolve('../experiments').normalize())
    def spec = legacy.experiment.ExperimentParameters.read(experimentFile)
    def col = new legacy.relation.Column()
    def localBuild = [repository: params.repository, threads: params.build_threads]

    def memberValues = spec.dimensions.member?.values()
    def memberCount = memberValues?.size()
    assert memberCount && memberValues.every { value -> value instanceof Integer } &&
        memberValues.toSet() == (1..memberCount).toSet() :
        'Expected member values 1 through the largest ensemble size'
    def repetitions = spec.dimensions.repetition?.values()
    assert repetitions && repetitions.every { value -> value instanceof Integer && value > 0 } &&
        repetitions.toSet().size() == repetitions.size() : 'Expected distinct positive integer repetitions'

    def graphInput = spec.parameters('graph')
    GRAPHS(graphInput.tuples(col.graph.path), params.graph_dir)
    def graphs = graphInput.attach(col.graph.file.from(GRAPHS.out.graph))

    def targets = ['mt_kahypar', 'natural_cuts']
    def builds = spec.parameters('build', defaults: params.sources.mt_kahypar, overrides: localBuild)
    BUILD(builds.tuples(col.build, targets))
    def tools = builds.select().expand('tool', targets)
        .attach(col.executable.from(BUILD.out.executables))

    // Each repetition gets a disjoint range of seeds. Sizes share prefixes of that range.
    def seeds = spec.dimension('repetition').join(spec.dimension('member'))
    def naturalCuts = tools.fix(tool: 'natural_cuts')
    def regionInput = graphs.join(naturalCuts)
        .join(spec.parameters('regions', defaults: [method: 'voronoi-regions', options: [:]])).join(seeds)
        .extend(col.regions.options.seed.from { row -> (row.repetition - 1L) * memberCount + row.member })
    REGIONS(regionInput.tuples(col.executable, col.graph.file, col.regions.method, col.regions.options))
    def regions = regionInput.drop(col.executable).attach(col.regions.partition.from(REGIONS.out.partition))

    def edgeInput = regions.join(naturalCuts)
        .join(spec.parameters('edges', defaults: [method: 'region-cuts', options: [:]]))
    EDGES(edgeInput.tuples(col.executable, col.graph.file, col.regions.partition, col.edges.method, col.edges.options))
    def edges = edgeInput.drop(col.executable).attach(col.edges.file.from(EDGES.out.edges))

    // Retain the individual memberships for the association table before grouping.
    def ensembleSizes = spec.parameters('ensemble')
    assert !ensembleSizes.dimensions.contains('member') : 'Ensemble size must be independent of member'
    def members = edges.join(ensembleSizes).where { row ->
        def size = row.ensemble.size
        assert size instanceof Integer && size >= 1 && size <= memberCount : "Invalid ensemble size: ${size}"
        row.member <= size
    }
    def grouped = members.collectOver('member', col.edges.file)
        .extend(col.ensemble.size.from { row -> row.edges.file.size() })
    COUNT_EDGE_OCCURRENCES(grouped.tuples(col.edges.file))
    def ensembles = grouped.drop(col.edges).attach(col.ensemble.counts.from(COUNT_EDGE_OCCURRENCES.out.output))

    def selectionOptions = spec.parameters('selection')
    def partitionOptions = spec.parameters('partition')
    assert !selectionOptions.dimensions.contains('member') && !partitionOptions.dimensions.contains('member') :
        'Selection and partition parameters must be independent of member'
    def thresholds = ensembles.join(selectionOptions)
        .expand('minimum_occurrences') { row -> occurrenceThresholds(row.ensemble.size, row.selection.fractions) }
    FILTER_ROWS_BY_VALUE(thresholds.tuples(col.ensemble.counts, { row -> row.key.minimum_occurrences }), 3, '>=')
    TAKE_COLUMNS(FILTER_ROWS_BY_VALUE.out.output, [1, 2])
    def selections = thresholds.select().attach(col.edges.file.from(TAKE_COLUMNS.out.output))

    def partitionInput = selections.join(graphs).join(tools.fix(tool: 'mt_kahypar'))
        .join(partitionOptions)
    PARTITION(partitionInput.tuples(col.executable, col.graph.file, col.edges.file, col.partition.options))

    def graphTable = new database.RelationTable('graphs', graphInput, GRAPHS.out.metadata)
    def buildTable = new database.RelationTable('builds', builds, BUILD.out.metadata)
    def regionTable = new database.RelationTable('voronoi_runs', regionInput, REGIONS.out.metadata)
        .references('graph_id', graphTable)
        .references('build_id', buildTable)
    def edgeTable = new database.RelationTable('natural_edge_runs', edgeInput, EDGES.out.metadata)
        .references('graph_id', graphTable)
        .references('build_id', buildTable)
        .references('region_run_id', regionTable)
    def ensembleTable = new database.RelationTable('edge_ensembles', ensembles)
        .references('graph_id', graphTable)
        .fields(size: col.ensemble.size, distinct_edges: { row -> util.FileUtils.countRows(row.ensemble.counts) })
    def memberTable = new database.RelationTable('ensemble_members', members)
        .references('ensemble_id', ensembleTable)
        .references('edge_run_id', edgeTable)
    def selectionTable = new database.RelationTable('edge_selections', selections)
        .references('ensemble_id', ensembleTable)
        .fields(minimum_occurrences: { row -> row.key.minimum_occurrences },
            total_natural_edges: { row -> util.FileUtils.countRows(row.edges.file) })
    def runs = new database.RelationTable('mt_kahypar_runs', partitionInput, PARTITION.out.metadata)
        .references('graph_id', graphTable)
        .references('build_id', buildTable)
        .references('selection_id', selectionTable)

    RESULTS(spec.name, experimentFile, [graphTable, buildTable, regionTable, edgeTable,
        ensembleTable, memberTable, selectionTable, runs])

    publish:
    run_database = RESULTS.out.result
}

output {
    run_database {
        mode 'copy'
        path { db, experimentName -> db >> "runs_${experimentName}.sqlite" }
    }
}
