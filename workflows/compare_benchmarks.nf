include { COMPARE_BENCHMARK_RESULTS } from '../modules/compare_benchmark_results.nf'

params {
    comparison: String
}

workflow {
    main:
    def manifest = file(params.comparison, checkIfExists: true)
    def config = experiment.ExperimentFile.read(manifest)
    util.Assertions.assertOnlyKeys(config, ['reference', 'series', 'match_columns'], 'comparison')
    assert config.series instanceof Map && config.series.size() >= 2 : 'Expected at least two named series'
    assert config.series.containsKey(config.reference) : 'Expected reference to name one series'
    def databases = []
    def series = config.series.collect { name, selection ->
        assert name instanceof String && name.trim() : 'Expected a nonempty series name'
        assert selection instanceof Map : "Expected a map for ${name}"
        util.Assertions.assertOnlyKeys(selection, ['database', 'where'], name)
        assert selection.database instanceof String && selection.database.trim() : "Missing database for ${name}"
        def database = manifest.parent.resolve(selection.database).normalize()
        assert database.isFile() : "Missing database: ${database}"
        if (!databases.contains(database)) databases.add(database)
        def filters = selection.getOrDefault('where', [:])
        assert filters instanceof Map : "Expected a column/value map for ${name}.where"
        [name: name, database: databases.indexOf(database), where: filters]
    }
    def settings = [reference: config.reference, series: series, match_columns: config.getOrDefault('match_columns', [])]
    COMPARE_BENCHMARK_RESULTS(databases, groovy.json.JsonOutput.toJson(settings),
        file("${projectDir}/../scripts/compare_benchmarks.py", checkIfExists: true))

    publish:
    comparison = COMPARE_BENCHMARK_RESULTS.out.database
}

output {
    comparison {
        mode 'copy'
    }
}
