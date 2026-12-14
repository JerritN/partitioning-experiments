include { BUILD_TOOLS } from '../build/build_tools.nf'

/**
 * Builds the tools selected by downstream bindings for each planned source.
 *
 * **Inputs**
 * `requests`: Source parameters and selections on the executables output.
 *
 * **Outputs**
 * `executables`: (build key, tool name, executable).
 * `rows`: (build key, references, revision and effective configuration).
 */
workflow BUILD_STAGE {
    take:
    requests

    main:
    BUILD_TOOLS(requests.map { request ->
        tuple(request.key, request.parameters, request.selections('executables'))
    })
    metadata = requests.map { request -> tuple(request.key, request) }
        .join(BUILD_TOOLS.out.builds, failOnDuplicate: true, failOnMismatch: true)
        .map { _key, request, commit, options ->
            request.metadataRow([requested_revision: request.parameters.revision, commit_sha: commit,
                repository: request.parameters.repository, build_options: util.SqlPlotResult.sortedJson(options),
                tools: groovy.json.JsonOutput.toJson(request.selections('executables'))])
        }

    emit:
    executables = BUILD_TOOLS.out.executables
    rows = metadata
}
