/**
 * Copies a file to a task output for publication.  
 *
 * **Inputs**  
 * `source`: File to copy.  
 *
 * **Outputs**  
 * `file`: Copy of the input with its original filename.  
 */
process COPY_FILE {
    input:
    path source, stageAs: 'input/*'

    output:
    path 'copy/*', arity: '1', emit: file

    script:
    def copy = new util.CommandBuilder('cp').add(source, 'copy/')
    new util.ScriptBuilder().addLine('mkdir -p copy').addCommand(copy).build()
}
