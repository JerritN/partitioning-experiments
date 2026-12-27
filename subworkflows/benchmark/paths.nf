include { DETECT_PATHS } from '../../modules/natural_cuts/detect_paths.nf'

/** Detect paths for (key, executable, graph, method, options). */
workflow PATHS {
    take:
    requests

    main:
    DETECT_PATHS(requests)
    completed = requests.join(DETECT_PATHS.out.paths, failOnDuplicate: true, failOnMismatch: true)

    emit:
    paths = DETECT_PATHS.out.paths
    metadata = completed.map { key, _exe, _graph, method, opts, paths ->
        tuple(key, [method: method, options: util.SqlPlotResult.sortedJson(opts),
            total_paths: util.FileUtils.countRows(paths)])
    }
}
