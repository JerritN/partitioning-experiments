package util

import java.nio.file.Files
import java.nio.file.Path

class FileUtils {
    /** Counts lines, including a final line without a newline. An empty file has zero rows. */
    static long countRows(Path file) {
        return Files.lines(file).withCloseable { lines -> lines.count() }
    }

    /** Read the original METIS vertex and undirected edge counts without scanning the graph. */
    static Map metisCounts(Path path) {
        Files.newBufferedReader(path).withCloseable { reader ->
            String line
            while ((line = reader.readLine()) != null) {
                def header = line.trim()
                if (!header || header.startsWith('%')) continue
                def fields = header.tokenize()
                if (fields.size() >= 2 && fields.take(2).every { field -> field ==~ /[0-9]+/ && field.isLong() }) {
                    return [node_count: fields[0].toLong(), edge_count: fields[1].toLong()]
                }
                break
            }
            throw new IllegalArgumentException("Expected node and edge counts in METIS header: ${path}")
        }
    }
}
