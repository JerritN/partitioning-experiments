include { SPLIT_EDGES_BY_PARTITION } from '../../modules/split_edges_by_partition.nf'
include { MT_KAHYPAR } from '../../modules/mt_kahypar.nf'

/**
 * Runs Mt-KaHyPar with optional edge guidance.  
 *
 * **Inputs**  
 * `requests`: Resolved graph, executable and optional edges roles.  
 *
 * **Outputs**  
 * `partition`: (partition key, partition file).  
 * `rows`: (partition key, references, partitioner metadata including natural_edges_cut for guided runs).  
 */
workflow MT_KAHYPAR_STAGE {
    take:
    requests

    main:
    prepared = requests.map { run, inputs ->
        def defaults = [file_format: 'metis']
        if (inputs.containsKey('edges')) defaults += [edge_metadata_type: 'natural_edge', c_rating_edge_metadata: 'ignore']
        def opts = defaults + run.inputs.getOrDefault('options', [:])
        assert opts.file_format == 'metis' : 'Expected a METIS graph'
        assert !inputs.containsKey('edges') || opts.edge_metadata_type == 'natural_edge' : 'Expected natural-edge metadata'
        tuple(run, inputs, opts)
    }
    MT_KAHYPAR(prepared.map { run, inputs, opts ->
        tuple(run.key, inputs.executable[0], inputs.graph[0], [], inputs.edges ? inputs.edges[0] : [], opts)
    })
    metadata = prepared.map { run, inputs, opts ->
        tuple(run.key, run, inputs.edges ?: [], [mt_kahypar_options: util.SqlPlotResult.sortedJson(opts)])
    }
    completed = metadata.join(MT_KAHYPAR.out.result, failOnDuplicate: true, failOnMismatch: true)
        .join(MT_KAHYPAR.out.partition, failOnDuplicate: true, failOnMismatch: true)
        .map { _key, run, edges, fields, result, partition ->
            tuple(run, util.SqlPlotResult.mergeFields(util.SqlPlotResult.parseTyped(result.text), fields), partition, edges)
        }.branch { _run, _fields, _partition, edges ->
            guided: edges as boolean
            plain: true
        }
    SPLIT_EDGES_BY_PARTITION(completed.guided.map { run, _fields, partition, edges -> tuple(run.key, partition, edges[0]) })
    guidedRows = completed.guided.map { run, fields, _partition, _edges -> tuple(run.key, run, fields) }
        .join(SPLIT_EDGES_BY_PARTITION.out.between, failOnDuplicate: true, failOnMismatch: true)
        .map { _key, run, fields, cut ->
            run.metadataRow(util.SqlPlotResult.mergeFields(fields, [natural_edges_cut: util.FileUtils.countRows(cut)]))
        }
    plainRows = completed.plain.map { run, fields, _partition, _edges -> run.metadataRow(fields) }

    emit:
    partition = MT_KAHYPAR.out.partition
    rows = guidedRows.mix(plainRows)
}
