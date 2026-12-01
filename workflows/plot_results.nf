include { POPULATE_SQLPLOT_TEMPLATE } from '../modules/populate_sqlplot_template.nf'
include { COMPILE_LATEX } from '../modules/compile_latex.nf'

params {
    database: String
    templates: String
    render_pdf: Boolean = false
}

workflow {
    main:
    def database = file(params.database, glob: false, checkIfExists: true)
    assert database.isFile() : "Expected a SQLite database file: ${database}"

    // Keep template subdirectories below the fixed part of the glob in the output.
    def firstMatch = params.templates.replaceFirst(/[*?\[\{].*$/, 'match')
    def templateRoot = file(firstMatch, glob: false).parent
    def templates = channel.fromPath(params.templates, checkIfExists: true).map { template ->
        assert template.name.endsWith('.tex') : "Expected a .tex template: ${template}"
        tuple(templateRoot.relativize(template).toString(), template)
    }

    POPULATE_SQLPLOT_TEMPLATE(templates, database)
    if (params.render_pdf) {
        COMPILE_LATEX(POPULATE_SQLPLOT_TEMPLATE.out.tex)
    }

    publish:
    figures = POPULATE_SQLPLOT_TEMPLATE.out.tex
    documents = params.render_pdf ? COMPILE_LATEX.out.pdf : channel.empty()
}

output {
    figures {
        mode 'copy'
        path { key, tex -> tex >> "${key}" }
    }
    documents {
        mode 'copy'
        path { key, pdf -> pdf >> "${key.dropRight(4)}.pdf" }
    }
}
