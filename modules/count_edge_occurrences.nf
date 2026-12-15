/**
 * Counts how many input files contain each undirected edge.  
 *
 * **Inputs**  
 * `key`: Caller-supplied key, passed through unchanged.  
 * `edge_files`: One or more whitespace-delimited files with two 1-based node IDs per row.  
 * Additional columns are ignored. Duplicate and reversed pairs count once per file.  
 *
 * **Outputs**  
 * `output`: Rows of `u v count` sorted by node IDs with `u <= v` (`output.txt`).  
 * Empty if all input files are empty.  
 */
process COUNT_EDGE_OCCURRENCES {
    input:
    tuple val(key), path(edge_files, stageAs: 'inputs??/edges.txt', arity: '1..*')

    output:
    tuple val(key), path('output.txt'), emit: output

    script:
    def program = '''
        NF < 2 || $1 !~ /^[0-9]+$/ || $2 !~ /^[0-9]+$/ || $1 < 1 || $2 < 1 {
            print FILENAME ":" FNR ": expected two positive node IDs" > "/dev/stderr"
            exit 1
        }
        {
            u = $1
            v = $2
            sub(/^0+/, "", u)
            sub(/^0+/, "", v)
            # Compare decimal strings without rounding large IDs.
            if (length(u) > length(v) || (length(u) == length(v) && "x" u > "x" v))
                edge = v " " u
            else
                edge = u " " v
            if (last[edge] != FILENAME) {
                last[edge] = FILENAME
                count[edge]++
            }
        }
        END {
            for (edge in count) print edge, count[edge]
        }
    '''.stripIndent()
    def command = new util.CommandBuilder('awk')
        .add(program)
        .addAll(edge_files)
        .addUnwrapped('| sort -k1,1n -k2,2n > output.txt')

    return new util.ScriptBuilder()
        .addLine('set -o pipefail')
        .addLine('export LC_ALL=C')
        .addCommand(command)
        .build()
}
