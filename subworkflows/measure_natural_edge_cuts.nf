include { SPLIT_EDGES_BY_PARTITION } from '../modules/split_edges_by_partition.nf'

/**
 * Counts retained edges and how many cross each partition.  
 *
 * **Inputs**  
 * `edges`: One (filter key, edge file) per filter run.  
 * `partitions`: One (partition key, partition file) per partition.  
 * `partitionKeysByFilter`: Map from each filter key to the partition keys using its edges.  
 *
 * **Outputs**  
 * `measurements`: One (partition key, fields) with natural_edges_cut and total_natural_edges.  
 */
workflow MEASURE_NATURAL_EDGE_CUTS {
    take:
    edges
    partitions
    partitionKeysByFilter

    main:
    def edgesByPartition = edges.flatMap { filterKey, file ->
        def total = util.FileUtils.countRows(file)
        partitionKeysByFilter.getOrDefault(filterKey, []).collect { key -> tuple(key, file, total) }
    }
    def totals = edgesByPartition.map { key, _file, total -> tuple(key, total) }
    def inputs = partitions.join(edgesByPartition, failOnDuplicate: true, failOnMismatch: true)
        .map { key, partition, file, _total -> tuple(key, partition, file) }
    SPLIT_EDGES_BY_PARTITION(inputs)
    def counts = SPLIT_EDGES_BY_PARTITION.out.between.join(totals, failOnDuplicate: true, failOnMismatch: true)
        .map { key, cut, total -> tuple(key, [natural_edges_cut: util.FileUtils.countRows(cut), total_natural_edges: total]) }

    emit:
    measurements = counts
}
