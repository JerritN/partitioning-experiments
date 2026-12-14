include { SPLIT_EDGES_BY_PARTITION } from '../../modules/split_edges_by_partition.nf'
include { MT_KAHYPAR } from '../../modules/mt_kahypar.nf'

/**
 * Runs Mt-KaHyPar with optional edge guidance.  
 *
 * **Inputs**  
 * `requests`: Resolved graph, executable and optional edges and initial_partition roles.
 *
 * **Outputs**  
 * `partition`: (partition key, partition file).  
 * `result`, `tool_log`: (partition key, file).
 * `rows`: (partition key, references, partitioner metadata including natural_edges_cut for guided runs).  
 */
workflow MT_KAHYPAR_STAGE {
    take:
    requests

    main:
    prepared = requests.map { request ->
        def edges = request.inputs.optional('edges', [])
        def defaults = [file_format: 'metis']
        if (edges) defaults += [edge_metadata_type: 'natural_edge', c_rating_edge_metadata: 'ignore']
        def opts = defaults + request.parameters.getOrDefault('options', [:])
        assert opts.file_format == 'metis' : 'Expected a METIS graph'
        assert !edges || opts.edge_metadata_type == 'natural_edge' : 'Expected natural-edge metadata'
        tuple(request, edges, opts)
    }
    MT_KAHYPAR(prepared.map { request, edges, opts ->
        tuple(request.key, request.inputs.executable, request.inputs.graph,
            request.inputs.optional('initial_partition', []), edges, opts)
    })
    metadata = prepared.map { request, edges, opts ->
        tuple(request.key, request, edges, [mt_kahypar_options: util.SqlPlotResult.sortedJson(opts)])
    }
    completed = metadata.join(MT_KAHYPAR.out.result, failOnDuplicate: true, failOnMismatch: true)
        .join(MT_KAHYPAR.out.partition, failOnDuplicate: true, failOnMismatch: true)
        .map { _key, request, edges, fields, result, partition ->
            tuple(request, util.SqlPlotResult.mergeFields(util.SqlPlotResult.parseTyped(result.text), fields), partition, edges)
        }.branch { _run, _fields, _partition, edges ->
            guided: edges as boolean
            plain: true
        }
    SPLIT_EDGES_BY_PARTITION(completed.guided.map { request, _fields, partition, edges -> tuple(request.key, partition, edges) })
    guidedRows = completed.guided.map { request, fields, _partition, _edges -> tuple(request.key, request, fields) }
        .join(SPLIT_EDGES_BY_PARTITION.out.between, failOnDuplicate: true, failOnMismatch: true)
        .map { _key, request, fields, cut ->
            request.metadataRow(util.SqlPlotResult.mergeFields(fields, [natural_edges_cut: util.FileUtils.countRows(cut)]))
        }
    plainRows = completed.plain.map { request, fields, _partition, _edges -> request.metadataRow(fields) }

    emit:
    partition = MT_KAHYPAR.out.partition
    result = MT_KAHYPAR.out.result
    tool_log = MT_KAHYPAR.out.log
    rows = guidedRows.mix(plainRows)
}
