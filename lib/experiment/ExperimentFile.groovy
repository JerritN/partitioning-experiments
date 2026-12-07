package experiment

import java.nio.file.Files
import java.nio.file.Path
import org.yaml.snakeyaml.LoaderOptions
import org.yaml.snakeyaml.Yaml
import org.yaml.snakeyaml.constructor.SafeConstructor

class ExperimentFile {
    /** Resolve explicit paths at launch; fall back to bundled examples only for a bare name. */
    static Path resolve(String argument, Path launchDirectory, Path examplesDirectory) {
        Path input = Path.of(argument)
        Path path = launchDirectory.resolve(input).normalize()
        if (!Files.exists(path) && !input.isAbsolute() && input.parent == null) {
            path = examplesDirectory.resolve(input)
        }
        if (!Files.isRegularFile(path)) throw new IllegalArgumentException("Experiment file not found: ${path}")
        path
    }

    static Map read(Path path) {
        try {
            def settings = new LoaderOptions()
            settings.allowDuplicateKeys = false
            def yaml = new Yaml(new SafeConstructor(settings))
            def document = yaml.load(Files.readString(path))
            if (!(document instanceof Map)) throw new IllegalArgumentException('Expected an experiment map')
            return document
        } catch (Exception e) {
            throw new IllegalArgumentException("Cannot load experiment ${path}: ${e.message}", e)
        }
    }
}
