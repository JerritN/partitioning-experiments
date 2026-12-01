/**
 * Populates a LaTeX template from a SQLite database using sqlplot-tools.  
 *
 * **Inputs**  
 * `key`: Caller-supplied key, passed through unchanged.  
 * `template`: Self-contained LaTeX file containing sqlplot-tools directives.  
 * `database`: SQLite database queried by the template.  
 * The `sqlplot-tools` executable with SQLite support must be available on `PATH`.  
 *
 * **Outputs**  
 * `tex`: Populated LaTeX file paired with the original key.  
 */
process POPULATE_SQLPLOT_TEMPLATE {
    input:
    tuple val(key), path(template, stageAs: 'template.tex')
    path database, stageAs: 'results.sqlite'

    output:
    tuple val(key), path('figure.tex'), emit: tex

    script:
    // sqlplot-tools rewrites its template in place.
    """
    cp template.tex figure.tex
    sqlplot-tools -D sqlite:results.sqlite figure.tex
    """
}
