include { SPLIT_EDGES_BY_PARTITION } from '../modules/split_edges_by_partition.nf'

/**
 * Collects guided partition results and counts the natural edges cut.  
 *
 * **Inputs**  
 * `requests`, `partitions`, `results`: Resolved partition runs and keyed partitioner outputs.  
 * `filterIds`, `partitionIds`: Database IDs by run key.  
 *
 * **Outputs**  
 * `table`: The region_filter_partition_runs JSON Lines file.  
 */
workflow GUIDED_PARTITION_TABLE {
    take:
    requests
    partitions
    results
    filterIds
    partitionIds

    main:
    edges = requests.map { run, inputs -> tuple(run.key, inputs.edges[0]) }
    SPLIT_EDGES_BY_PARTITION(partitions.join(edges, failOnDuplicate: true, failOnMismatch: true))
    ids = requests.map { run, inputs ->
        tuple(run.key, [partition_run_id: partitionIds[run.key], filter_run_id: filterIds[run.dependencies.edges]])
    }
    rows = results.join(ids, failOnDuplicate: true, failOnMismatch: true)
        .join(SPLIT_EDGES_BY_PARTITION.out.between, failOnDuplicate: true, failOnMismatch: true)
        .map { key, result, runIds, cut ->
            def fields = runIds + [natural_edges_cut: util.FileUtils.countRows(cut)]
            groovy.json.JsonOutput.toJson(util.SqlPlotResult.mergeFields(result, fields))
        }.collectFile(name: 'region_filter_partition_runs.jsonl', newLine: true, sort: true)

    emit:
    table = rows
}
