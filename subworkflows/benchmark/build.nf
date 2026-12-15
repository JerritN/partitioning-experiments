include { BUILD_TOOLS } from '../build/build_tools.nf'

/** Build (key, source, targets) together. Only executable keys gain a tool label. */
workflow BUILD {
    take:
    requests

    main:
    BUILD_TOOLS(requests)
    completed = requests.join(BUILD_TOOLS.out.builds, failOnDuplicate: true, failOnMismatch: true)

    emit:
    executables = BUILD_TOOLS.out.executables.map { key, name, binary -> tuple(key + [tool: name], binary) }
    metadata = completed.map { key, source, targets, commit, options ->
        tuple(key, [requested_revision: source.revision, repository: source.repository, commit_sha: commit,
            tools: groovy.json.JsonOutput.toJson(targets), build_options: util.SqlPlotResult.sortedJson(options)])
    }
}
