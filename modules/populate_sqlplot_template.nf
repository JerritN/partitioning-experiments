/**
 * Populates a LaTeX template from SQLite databases using sqlplot-tools.  
 *
 * **Inputs**  
 * `key`: Caller-supplied key, passed through unchanged.  
 * `template`: Self-contained LaTeX file containing sqlplot-tools directives.  
 * `databases`, `aliases`: Ordered input files and corresponding staging names.  
 * `use_primary`: Open the first database as the default connection.  
 * The `sqlplot-tools` executable with SQLite support must be available on `PATH`.  
 *
 * **Outputs**  
 * `tex`: Populated LaTeX file paired with the original key.  
 */
process POPULATE_SQLPLOT_TEMPLATE {
    input:
    tuple val(key), path(template, stageAs: 'template.tex')
    path databases, stageAs: 'input????/*', arity: '1..*'
    val aliases
    val use_primary

    output:
    tuple val(key), path('figure.tex'), emit: tex

    script:
    def script = new util.ScriptBuilder()
    databases.eachWithIndex { database, i ->
        script.addCommand(new util.CommandBuilder('ln').add('-s', database, "${aliases[i]}.sqlite"))
    }
    // sqlplot-tools rewrites its template in place.
    script.addLine('cp template.tex figure.tex')
    def plot = new util.CommandBuilder('sqlplot-tools')
    if (use_primary) {
        plot.add('-D', "sqlite:${aliases.first()}.sqlite")
    }
    script.addCommand(plot.add('figure.tex')).build()
}
