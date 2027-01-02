/** Run twice, the second time with -resume, to exercise cached key deserialization. */
process PASS_KEY {
    input:
    tuple val(key), val(number)

    output:
    tuple val(key), path('number.txt')

    script:
    """
    echo ${number} > number.txt
    """
}

workflow {
    def key = new relation.DimensionKey([member:1, fraction:0.250, graph:'a', enabled:false, optional:null])
    PASS_KEY(channel.of(tuple(key, 17)))
    PASS_KEY.out.toList().view { outputs ->
        assert outputs.size() == 1
        def (actual, output) = outputs.first()
        def expected = new relation.DimensionKey([optional:null, graph:'a', enabled:false, fraction:0.250, member:1])
        assert actual instanceof relation.DimensionKey
        assert actual == expected
        assert actual['fraction'].scale() == 3
        assert actual.contains('optional') && actual['optional'] == null
        assert [(expected):17][actual] == output.text.trim().toInteger()
        assert actual.select(['member']) == new relation.DimensionKey([member:1])
        'Process key passed'
    }
}
