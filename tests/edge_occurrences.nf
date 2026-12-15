include { COUNT_EDGE_OCCURRENCES } from '../modules/count_edge_occurrences.nf'
include { FILTER_ROWS_BY_VALUE; FILTER_ROWS_BY_VALUE as BELOW } from '../modules/filter_rows_by_value.nf'
include { TAKE_COLUMNS } from '../modules/take_columns.nf'

process EDGE_FIXTURES {
    output:
    path '*/natural_edges.txt', emit: files
    path 'empty.txt', emit: empty
    path 'values.txt', emit: numbers

    script:
    '''
    mkdir -p first second third
    printf '10 2 extra\n3 1\n02 010\n1 3\n' > first/natural_edges.txt
    printf '2 10\n10 11\n' > second/natural_edges.txt
    printf '10 2\n3 1\n' > third/natural_edges.txt
    touch empty.txt
    printf 'first  -1e-1 data\nsecond .25\nthird +0.125\n' > values.txt
    '''
}

workflow {
    EDGE_FIXTURES()
    BELOW(EDGE_FIXTURES.out.numbers.map { table -> tuple('numeric', table, 0.25) }, 2, '<')
    BELOW.out.output.view { key, matches ->
        assert key == 'numeric'
        assert matches.text.readLines() == ['first  -1e-1 data', 'third +0.125']
        'Numeric comparison and row preservation passed'
    }

    def inputs = EDGE_FIXTURES.out.files.combine(EDGE_FIXTURES.out.empty).flatMap { files ->
        [tuple([group:'all'], files), tuple([group:'empty'], [files.last()])]
    }
    COUNT_EDGE_OCCURRENCES(inputs)
    def requests = COUNT_EDGE_OCCURRENCES.out.output.flatMap { key, counts ->
        if (key.group == 'empty') {
            assert counts.text == ''
            return []
        }
        assert counts.text.readLines() == ['1 3 2', '2 10 3', '10 11 1']
        [1, 2, 3, 4].collect { minimum -> tuple(key + [minimum:minimum], counts, minimum) }
    }
    FILTER_ROWS_BY_VALUE(requests, 3, '>=')
    TAKE_COLUMNS(FILTER_ROWS_BY_VALUE.out.output, [1, 2])
    TAKE_COLUMNS.out.output.toList().view { outputs ->
        assert outputs.size() == 4
        def expected = [['1 3','2 10','10 11'], ['1 3','2 10'], ['2 10'], []]
        outputs.each { key, pairs ->
            assert key.group == 'all'
            assert pairs.text.readLines() == expected[key.minimum - 1]
        }
        'Edge aggregation and threshold selection passed'
    }
}
