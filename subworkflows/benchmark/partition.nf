include { MT_KAHYPAR } from '../../modules/mt_kahypar.nf'
include { SPLIT_EDGES_BY_PARTITION } from '../../modules/split_edges_by_partition.nf'

/** Partition (key, executable, graph, edge pairs or [], options) and measure guided cuts. */
workflow PARTITION {
    take:
    requests

    main:
    prepared = requests.map { key, executable, graph, edges, options ->
        def defaults = [file_format: 'metis']
        if (edges) defaults += [edge_metadata_type: 'natural_edge', c_rating_edge_metadata: 'ignore']
        def opts = defaults + (options ?: [:])
        assert opts.file_format == 'metis' : 'Expected a METIS graph'
        assert !edges || opts.edge_metadata_type == 'natural_edge' : 'Expected natural-edge metadata'
        tuple(key, executable, graph, [], edges, opts)
    }
    MT_KAHYPAR(prepared)
    completed = prepared.map { key, _exe, _graph, _initial, edges, opts -> tuple(key, edges, opts) }
        .join(MT_KAHYPAR.out.partition, failOnDuplicate: true, failOnMismatch: true)
    split = completed.branch { key, edges, _opts, partition ->
        guided: edges
            return tuple(key, partition, edges)
        plain: true
            return tuple(key, [:])
    }
    SPLIT_EDGES_BY_PARTITION(split.guided)
    counts = SPLIT_EDGES_BY_PARTITION.out.between.map { key, pairs ->
        tuple(key, [natural_edges_cut: util.FileUtils.countRows(pairs)])
    }.mix(split.plain)
    results = completed.map { key, _edges, opts, _partition ->
        tuple(key, [mt_kahypar_options: util.SqlPlotResult.sortedJson(opts)])
    }.join(counts, failOnDuplicate: true, failOnMismatch: true)
        .join(MT_KAHYPAR.out.result, failOnDuplicate: true, failOnMismatch: true)

    emit:
    partition = MT_KAHYPAR.out.partition
    partition_log = MT_KAHYPAR.out.log
    metadata = results.map { key, options, stats, result ->
        tuple(key, util.SqlPlotResult.mergeFields(util.SqlPlotResult.parseTyped(result.text), options + stats))
    }
}
