/**
 * Selects rows by comparing a numeric column with a threshold.  
 *
 * **Inputs**  
 * `key`: Caller-supplied key, passed through unchanged.  
 * `input_file`: Whitespace-delimited table.  
 * `threshold`: Numeric comparison value for this input.  
 * `column`: 1-based position of the numeric column.  
 * `operator`: Comparison of the column against the threshold (`<`, `<=`, `==`, `!=`, `>=`, `>`).  
 *
 * **Outputs**  
 * `output`: Matching rows in input order (`output.txt`). Empty if no rows match.  
 */
process FILTER_ROWS_BY_VALUE {
    input:
    tuple val(key), path(input_file, stageAs: 'input/*'), val(threshold)
    val(column)
    val(operator)

    output:
    tuple val(key), path('output.txt'), emit: output

    script:
    assert column instanceof Integer && column > 0 : "Expected a positive column"
    assert operator in ['<', '<=', '==', '!=', '>=', '>'] : "Invalid comparison: ${operator}"
    assert threshold instanceof Number && Double.isFinite(threshold.doubleValue()) : "Expected a finite threshold"

    def program = '''
        $col !~ /^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][+-]?[0-9]+)?$/ {
            print FILENAME ":" FNR ": expected a number in column " col > "/dev/stderr"
            exit 1
        }
    '''.stripIndent() + '($col + 0) ' + operator + ' (threshold + 0)'
    def command = new util.CommandBuilder('awk')
        .add('-v', "col=${column}", '-v', "threshold=${threshold}")
        .add(program, input_file)
        .addUnwrapped('>')
        .add('output.txt')

    return new util.ScriptBuilder()
        .addLine('export LC_ALL=C')
        .addCommand(command)
        .build()
}
