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
 * `total_edges`: One (filter key, number of retained edges) per filter.  
 * `cut_edges`: One (partition key, number of retained edges cut) per partition.  
 */
workflow MEASURE_NATURAL_EDGE_CUTS {
    take:
    edges
    partitions
    partitionKeysByFilter

    main:
    def edgesByPartition = edges.flatMap { filterKey, file ->
        partitionKeysByFilter.getOrDefault(filterKey, []).collect { key -> tuple(key, file) }
    }
    SPLIT_EDGES_BY_PARTITION(partitions.join(edgesByPartition, failOnDuplicate: true, failOnMismatch: true))

    emit:
    total_edges = edges.map { key, file -> tuple(key, util.FileUtils.countRows(file)) }
    cut_edges = SPLIT_EDGES_BY_PARTITION.out.between.map { key, file -> tuple(key, util.FileUtils.countRows(file)) }
}
