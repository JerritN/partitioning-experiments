def resolveGraphInput(run, graphDir, stageLabel) {
    def where = "${stageLabel}.inputs for ${run.choices}"
    util.Assertions.assertOnlyKeys(run.inputs, ['path'], where)
    def name = run.inputs.path
    util.Assertions.assertThat(name instanceof String && name.trim(), "Expected a nonempty graph path at ${where}")
    def path = graphDir.resolve(name).normalize()
    util.Assertions.assertThat(path.isFile(), "Missing graph at ${where}: ${path}")
    return [id: name, file: path]
}

def readToolOptions(run, stageLabel) {
    def where = "${stageLabel}.inputs for ${run.choices}"
    util.Assertions.assertOnlyKeys(run.inputs, ['options'], where)
    def options = run.inputs.getOrDefault('options', [:])
    util.Assertions.assertThat(options instanceof Map, "Expected an options map at ${where}")
    return options
}

def sortedJson(fields) {
    groovy.json.JsonOutput.toJson(new TreeMap(fields))
}
