include { BUILD_CMAKE_FROM_GIT } from '../build/build_cmake_from_git.nf'

/**
 * Builds the configured tool at each planned revision.  
 *
 * **Inputs**  
 * `requests`, `repository`, `tool`, `threads`: Build plan, checkout, CMake settings and parallelism.  
 *
 * **Outputs**  
 * `binary`: (build key, executable).  
 * `rows`: (build key, references, requested revision and resolved commit fields).  
 */
workflow BUILD_STAGE {
    take:
    requests
    repository
    tool
    threads

    main:
    def options = [preset: tool.cmake_preset, target: tool.target, binary: tool.binary, threads: threads]
    if (tool.definitions != null) options.definitions = tool.definitions
    BUILD_CMAKE_FROM_GIT(requests.map { run, _unused ->
        tuple(run.key, repository, run.inputs.revision, options)
    })

    builds = BUILD_CMAKE_FROM_GIT.out.binary
    revisions = requests.map { run, _unused -> tuple(run.key, run) }

    emit:
    binary = builds.map { key, _commit, file -> tuple(key, file) }
    rows = revisions.join(builds, failOnDuplicate: true, failOnMismatch: true).map { _key, run, commit, _file ->
        run.metadataRow([requested_revision: run.inputs.revision, commit_sha: commit])
    }
}
