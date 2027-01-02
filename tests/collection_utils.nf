workflow {
    def expression = { throw new AssertionError('Executed a closure during traversal') }
    def template = [options:[seed:7, flags:[], threads:4], nested:[[seed:11], expression], other:null]
    def leaves = []
    util.CollectionUtils.eachLeaf(template) { leaf -> leaves.add(leaf) }
    assert leaves == [7, 4, 11, expression, null]

    def mapped = util.CollectionUtils.mapLeaves(template) { leaf -> [original:leaf] }
    assert mapped.options.seed == [original:7]
    assert mapped.options.flags == []
    assert mapped.nested == [[seed:[original:11]], [original:expression]]
    assert mapped.other == [original:null]
    assert template.options.seed == 7
    assert util.CollectionUtils.mapLeaves(null) { leaf -> [leaf] } == [null]
    println 'Leaf traversal passed'
}
