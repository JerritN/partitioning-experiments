/**
 * Compiles a self-contained LaTeX document to PDF.  
 *
 * **Inputs**  
 * `key`: Caller-supplied key, passed through unchanged.  
 * `source`: LaTeX source file.  
 * The `pdflatex` executable and the packages used by the document must be available.  
 *
 * **Outputs**  
 * `pdf`: Compiled PDF file paired with the original key.  
 */
process COMPILE_LATEX {
    input:
    tuple val(key), path(source, stageAs: 'figure.tex')

    output:
    tuple val(key), path('figure.pdf'), emit: pdf

    script:
    """
    pdflatex -no-shell-escape -interaction=nonstopmode -halt-on-error figure.tex
    """
}
