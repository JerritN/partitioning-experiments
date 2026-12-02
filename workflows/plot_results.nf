include { POPULATE_SQLPLOT_TEMPLATE } from '../modules/populate_sqlplot_template.nf'
include { COMPILE_LATEX } from '../modules/compile_latex.nf'

params {
    database: String = ''
    databases: String = ''
    templates: String
    render_pdf: Boolean = false
}

workflow {
    main:
    assert params.database.isEmpty() != params.databases.isEmpty() : 'Supply --database or --databases'
    def sources = params.database ? [results: params.database] : new groovy.json.JsonSlurper().parseText(params.databases)
    assert sources instanceof Map && sources : 'Expected a JSON object mapping names to database paths'
    def databases = sources.collect { alias, location ->
        assert alias ==~ /[A-Za-z_][A-Za-z0-9_]*/ : "Invalid database name: ${alias}"
        assert location instanceof String && location : "Missing database path for ${alias}"
        def database = file(location, glob: false, checkIfExists: true)
        assert database.isFile() : "Expected a SQLite database file: ${database}"
        database
    }

    // Keep template subdirectories below the fixed part of the glob in the output.
    def firstMatch = params.templates.replaceFirst(/[*?\[\{].*$/, 'match')
    def templateRoot = file(firstMatch, glob: false).parent
    def templates = channel.fromPath(params.templates, checkIfExists: true).map { template ->
        assert template.name.endsWith('.tex') : "Expected a .tex template: ${template}"
        tuple(templateRoot.relativize(template).toString(), template)
    }

    POPULATE_SQLPLOT_TEMPLATE(templates, databases, sources.keySet().toList(), !params.database.isEmpty())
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
