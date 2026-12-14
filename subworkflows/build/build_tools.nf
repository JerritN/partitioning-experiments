include { BUILD_CMAKE_FROM_GIT } from './build_cmake_from_git.nf'

/**
 * Configures one build directory for all selected targets in a request.
 *
 * **Inputs**
 * `requests`: (key, source definition, requested tool names).
 *
 * **Outputs**
 * `executables`: (key, tool name, executable).
 * `builds`: (key, resolved commit, effective CMake options).
 */
workflow BUILD_TOOLS {
    take:
    requests

    main:
    prepared = requests.map { key, source, names ->
        assert names : "No tools selected for ${key}"
        def tools = names.collect { name ->
            def tool = source.tools[name]
            assert tool?.target && tool?.binary : "Missing target or binary for tool '${name}'"
            tool
        }
        // CMAKE_BUILD copies into one bin directory. Match by basename, never glob order.
        def labels = names.collectEntries { name ->
            [(source.tools[name].binary.tokenize('/').last()): name]
        }
        assert labels.size() == names.size() : "Duplicate executable filenames for ${names}"
        def options = [preset: source.preset, definitions: source.definitions ?: [:],
            threads: source.threads ?: 1, target: tools*.target.unique(), binary: tools*.binary]
        tuple(key, source.repository, source.revision, options, labels)
    }
    BUILD_CMAKE_FROM_GIT(prepared.map { key, repository, revision, options, _labels ->
        tuple(key, repository, revision, options)
    })
    built = prepared.map { key, _repository, _revision, options, labels -> tuple(key, options, labels) }
        .join(BUILD_CMAKE_FROM_GIT.out.binary, failOnDuplicate: true, failOnMismatch: true)

    emit:
    builds = built.map { key, options, _labels, commit, _files -> tuple(key, commit, options) }
    executables = built.flatMap { key, _options, labels, _commit, files ->
        def binaries = util.CollectionUtils.asList(files)
        assert binaries*.name.toSet() == labels.keySet() : "Unexpected executables for ${key}"
        binaries.collect { binary -> tuple(key, labels[binary.name], binary) }
    }
}
