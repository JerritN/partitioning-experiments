package legacy.relation

import groovy.transform.TupleConstructor

@TupleConstructor
class Assignment {
    final Column destination
    final Object source
}
