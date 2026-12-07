package util

class SqlPlotResult {
    static String sortedJson(Map fields) {
        groovy.json.JsonOutput.toJson(new TreeMap(fields))
    }

    /** Decode one Mt-KaHyPar record; tabs allow spaces inside field values. */
    static Map parse(String record) {
        decode(record) { name, value -> name in ['graph', 'algorithm'] ? value : parseNumberOrText(value) }
    }

    /** Infer literal booleans and numeric fields, with optional text or boolean overrides. */
    static Map parseTyped(String record, Map types = [:]) {
        decode(record) { name, value ->
            def type = types.get(name)
            if (type == String || name in ['graph', 'algorithm']) return value
            if (type == Boolean) {
                if (value.toLowerCase(Locale.ROOT) in ['true', '1']) return true
                if (value.toLowerCase(Locale.ROOT) in ['false', '0']) return false
                throw new IllegalArgumentException("Invalid boolean for ${name}: ${value}")
            }
            if (type != null) throw new IllegalArgumentException("Unsupported field type: ${type}")
            if (value.equalsIgnoreCase('true')) return true
            if (value.equalsIgnoreCase('false')) return false
            parseNumberOrText(value)
        }
    }

    private static Map decode(String record, Closure convert) {
        def lines = record.readLines()
        if (lines.size() != 1 || !(lines[0] ==~ /RESULT[ \t].+/)) {
            throw new IllegalArgumentException('Expected one RESULT record')
        }
        def line = lines.first()
        def fields = [:]
        def names = new HashSet<String>()
        line.substring(7).tokenize(line.contains('\t') ? '\t' : ' ').each { token ->
            int split = token.indexOf('=')
            if (split <= 0) throw new IllegalArgumentException("Expected a named RESULT field: ${token}")
            String name = token.substring(0, split)
            String value = token.substring(split + 1)
            if (!names.add(name.toLowerCase(Locale.ROOT))) {
                throw new IllegalArgumentException("Duplicate RESULT field: ${name}")
            }
            fields[name] = convert(name, value)
        }
        return fields
    }

    private static Object parseNumberOrText(String value) {
        if (value ==~ /[+-]?\d+/) {
            return value.isLong() ? value.toLong() : value
        }
        if (value ==~ /[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?/) {
            double number = value.toDouble()
            return Double.isFinite(number) ? number : value
        }
        return value
    }

    static Map mergeFields(Map reported, Map additional) {
        def existing = reported.keySet().collect { it.toLowerCase(Locale.ROOT) } as Set
        additional.keySet().each { name ->
            if (!existing.add(name.toLowerCase(Locale.ROOT))) {
                throw new IllegalArgumentException("Conflicting result column: ${name}")
            }
        }
        return reported + additional
    }

    /** Add named fields to a single sqlplot-tools RESULT record. */
    static String withFields(String record, Map fields) {
        def lines = record.readLines()
        if (lines.size() != 1 || !(lines[0] ==~ /RESULT[ \t].+/)) {
            throw new IllegalArgumentException('Expected one RESULT record')
        }

        String line = lines[0]
        // sqlplot-tools uses tabs as separators whenever the record contains a tab.
        def tokens = line.substring(7).tokenize(line.contains('\t') ? '\t' : ' ')
        def keys = tokens.collect { it.split('=', 2)[0].toLowerCase(Locale.ROOT) } as Set
        fields.each { key, value ->
            if (!(key ==~ /[A-Za-z_][A-Za-z0-9_]*/) || !keys.add(key.toLowerCase(Locale.ROOT))) {
                throw new IllegalArgumentException("Invalid or conflicting RESULT field: ${key}")
            }
            if (value == null || value.toString().find(/[\t\r\n]/)) {
                throw new IllegalArgumentException("Invalid value for RESULT field: ${key}")
            }
            tokens << "${key}=${value}"
        }
        return 'RESULT\t' + tokens.join('\t')
    }
}
