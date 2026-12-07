workflow {
    def fields = util.SqlPlotResult.parse('RESULT\tgraph=001\tcut=4\ttime=2e-3\tlabel=a b=c')
    assert fields == [graph: '001', cut: 4, time: 0.002d, label: 'a b=c']
    assert fields.cut instanceof Long
    def typed = util.SqlPlotResult.parseTyped('RESULT cut=1 enabled=0 flag=true label=001 ratio=1.5',
        [enabled: Boolean, label: String])
    assert typed == [cut: 1L, enabled: false, flag: true, label: '001', ratio: 1.5d]
    try {
        util.SqlPlotResult.mergeFields(fields, [CUT: 3])
        assert false : 'Expected a duplicate result column error'
    } catch (IllegalArgumentException e) {
        assert e.message.contains('CUT')
    }
}
