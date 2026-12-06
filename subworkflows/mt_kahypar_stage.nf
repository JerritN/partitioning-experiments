include { MT_KAHYPAR } from '../modules/mt_kahypar.nf'

/**
 * Runs Mt-KaHyPar with optional edge guidance.  
 *
 * **Inputs**  
 * `requests`: Resolved graph, executable and optional edges roles.  
 *
 * **Outputs**  
 * `partition`: (partition key, partition file).  
 * `rows`: (partition key, RESULT fields and partitioner metadata).  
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
        tuple(run.key, inputs.executable[1], inputs.graph[1], [], inputs.edges ? inputs.edges[0] : [], opts)
    })
    metadata = prepared.map { run, inputs, opts ->
        tuple(run.key, [dimension_choices: util.SqlPlotResult.sortedJson(run.choices),
            mt_kahypar_options: util.SqlPlotResult.sortedJson(opts), mt_kahypar_commit: inputs.executable[0]])
    }
    rows = metadata.join(MT_KAHYPAR.out.result, failOnDuplicate: true, failOnMismatch: true).map { key, row, result ->
        tuple(key, util.SqlPlotResult.mergeFields(util.SqlPlotResult.parse(result.text), row))
    }

    emit:
    partition = MT_KAHYPAR.out.partition
    rows = rows
}
