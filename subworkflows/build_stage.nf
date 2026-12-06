include { BUILD_CMAKE_FROM_GIT } from './build_cmake_from_git.nf'

/**
 * Builds the configured tool at each planned revision.  
 *
 * **Inputs**  
 * `stage`, `repository`, `tool`, `threads`: Build plan, checkout, CMake settings and parallelism.  
 *
 * **Outputs**  
 * `binary`: (build key, resolved commit, executable).  
 */
workflow BUILD_STAGE {
    take:
    stage
    repository
    tool
    threads

    main:
    def options = [preset: tool.cmake_preset, target: tool.target, binary: tool.binary, threads: threads]
    if (tool.definitions != null) options.definitions = tool.definitions
    BUILD_CMAKE_FROM_GIT(stage.requestsWith().map { run, unused ->
        tuple(run.key, repository, run.inputs.revision, options)
    })

    emit:
    binary = BUILD_CMAKE_FROM_GIT.out.binary
}
