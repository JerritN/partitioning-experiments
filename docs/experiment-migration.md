# Experiment infrastructure migration

This is the working plan and handoff for migrating the Nextflow benchmarks. It is self-contained so a fresh agent can implement a task without the design conversation. User-facing instructions for running the benchmarks live in [experiments/README.md](../experiments/README.md).

## Current handoff

| Item | State |
| --- | --- |
| Branch | `refactor/experiment-infrastructure` |
| Original baseline | `63992ea`, eight commits ahead of `main` at `4c677aa` |
| Next implementation | **R2 — switch rows, schema and channel boundaries together** |
| Verification | R1 complete. See the [verification log](#verification-log). |
| Open design work | Sampling validation, workflow decomposition, and the control used for scientific comparisons. None blocks R1 through S3. |

A short instruction is sufficient for a new agent.

> Read AGENTS.md and the migration guide. Implement R2 only, run its checks, update the handoff and commit the change. Report the commit, test results and any unresolved issues.

### How to maintain this guide

1. Check the current branch, working tree and relevant history. Reconcile this table with the actual code if work has landed since the last update. Preserve unrelated work.
2. Follow the selected task and the contracts in its section. Each R, P or S task is a proposed commit. W items are broader milestones. Keep production changes, adapted tests and the handoff together. Include the ID in the commit subject, for example `refactor: preserve dimension labels exactly (R1)`.
3. Run the checks for that task. Update the table above with the next task and append one line to the log below with the ID, outcome, tests run, skipped checks and any remaining gap. Use the ID to find the commit in Git history. Do not try to record a commit's own SHA inside it.
4. When a design decision changes, update the affected contract and future tasks here. Distinguish proposals from decisions. If a task uncovers a real conflict, describe a minimal failing example, record the affected decision and continue independent work. Leave the task open if its acceptance cases still fail.

## Strategy

Continue forward on this branch. Port the unfinished implementation in place. Keep the existing benchmark stack runnable until its last consumer moves. There is no need for another relation package, history rewrite or compatibility facade.

| Existing work | Disposition |
| --- | --- |
| `d826648`, `46d9590`, `948a362`, `b43f846` | Adapt the typed declarations, indexes, SQL renderer and writer in `lib/sql` and `subworkflows/sql`. Keep the Python SQLite execution process. |
| `fb8f1d0` | Preserve the isolation of `lib/legacy`. The current benchmarks also use `lib/database`, `subworkflows/write_database.nf` and `modules/load_sqlite_database.nf`. |
| `a20044f`, `bbd36f0`, `63992ea` | Keep useful traversal, key, channel and join code. Replace the nested value model and generic row transforms in `lib/relation`. |
| Five `workflows/bench_*.nf` entry points | Migrate one at a time after the new SQL path works. Keep each example YAML, README and database checks consistent with its workflow. |

**Dependency order.** R1–R5 build the relation API. P1 uses it for experiment parameters. S1–S3 adapt the SQL stack. S3 uses both P1 and S2. The first migrated benchmark follows S3. Workflow tasks below are planning items until their remaining decisions are settled.

| Task | Result to review |
| --- | --- |
| R1 | Key equality, hashing and process round trips agree. |
| R2 | Flat rows and validated channel boundaries replace nested column paths. |
| R3 | Workflow authors can construct and reshape inputs. |
| R4 | A row can produce several rows or dimension choices. |
| R5 | Grouping, lookup and joins preserve the intended multiplicity. |
| P1 | Experiment groups expand without exposing YAML dimensions to workflows. |
| S1 | Scalar encoding follows the agreed SQL types. |
| S2 | Each table projects independently and one consumer resolves identities. |
| S3 | A small experiment proves the complete path from parameters to SQLite. |

## Relation tasks

Use the existing `relation` package. A relation is an unordered collection of rows with a fixed set of dimensions and a fixed set of value columns. Duplicate keys and duplicate rows are valid. A table adds a uniqueness constraint on the full key. Dimension and column names occupy independent namespaces.

### R1 — Preserve dimension labels exactly

**Scope.** `lib/relation/DimensionKey.groovy`, `Choices.groovy` and their consumers in `tests/rows.nf` and `tests/dimension_key_process.nf`. Leave the old row and relation APIs intact in this commit.

- Remove label normalization and the unused `relation.Choices` class after checking consumers. File choice expansion belongs to P1. Keep identifier checks on dimension names. Accept null labels and arbitrary labels with stable equality and hashing.
- Copy and protect the outer label map. Preserve `Serializable`, the no-argument construction path, strict indexed access and the existing projection, drop, extend and merge operations. A present null differs from a missing name.
- Use matching Java equality and hash semantics for the label map and shared labels during merge. Groovy's numeric equality can disagree with map hashing. `Objects.equals` and the map's own hash are suitable. Key order is irrelevant.
- Replace normalization assertions. Test reordered names, hash lookup, conflicting shared labels, `1` versus `1L`, `1.0` versus `1.00` as BigDecimals, null, and an unchanged label through a real process. Use identical types and scale in the expected process key.

**Checks.** Run the relation suite below, including both key process invocations. Confirm the second execution actually used the cached task.

### R2 — Switch rows, schema and channel boundaries together

**Scope.** `lib/relation/{Row,Schema,Relation}.groovy`, remove the nonlegacy `Column` and `Values`, and port `tests/{rows,relations,values}.nf`. The existing relation calls `Row.resolve` and constructs `Values` directly. Migrate those callers in this commit so the package still compiles.

- Keep `Row` construction internal. Expose `row.key` and strict `row['column']`. A column can contain any object, including null. Use native access for nested payloads, e.g. `row['options'].seed`. Keep the channel private and expose read-only `dimensions` and `columns` on Relation.
- **Ownership.** At public boundaries, defensively copy caller-owned collections used as internal structure, including the ordered column names used for deferred tuple import. An internal caller may transfer a fresh, exclusively owned field map to `Row` without a second copy, or reuse an immutable map. Never mutate a transferred map or expose a mutable view. A map stored as a column value remains the user's payload and retains its identity.
- **Schema.** Use a small set of structural operations. Validate names and duplicates at construction and tuple shape at import. Share `Schema.merge` across joins to check disjoint columns once and combine the schemas. Keep operation-specific preconditions such as identical dimensions for `joinExact` explicit. Add `withColumns` and `withDimensions` when needed in R3. Avoid duplicating the full Relation API in Schema.
- **Row merge.** Internal `Row.merge` relies on the schema's column check. Merge keys through `DimensionKey.merge` and combine fields without scanning for collisions again or mutating either input.
- Replace `constant`, `fromValues`, `fromTuples`, expression extraction and arbitrary row constructors with the API below. Remove public `mapRows`, `flatMapRows`, generic `groupBy` and custom join combiners. Port the existing `where`, natural and exact joins and `mix` to flat rows now. Use the R5 join contracts here. Move the old grouping scenarios to the new group API in R5.
- Move applicable leaf traversal tests to `tests/collection_utils.nf` and retire `tests/values.nf`. Keep `util.CollectionUtils.eachLeaf/mapLeaves` for P1. Replace tests for obsolete APIs with checks of the equivalent supported behavior.

| Interface | Contract |
| --- | --- |
| `Relation.unit()` | One row, empty key and zero columns. Identity for natural join. |
| `Relation.empty(dimensions, columns)` | Zero rows, explicit schema retained. Identity for mixing matching schemas. |
| `Relation.fromChannel(channel, column)` | One dimensionless row per emission, whole item in one column. A list remains one value. |
| `Relation.fromKeyedTuples(dimensions, channel, String... columns)` | Require a leading DimensionKey with exactly the declared dimensions, followed by one item per named column in argument order. |
| `toChannel { row -> value }` | One non-null emission per row. Reject null before Nextflow can silently drop it. |
| `toKeyedTuples { row -> [a, b] }` | Prepend the original key to the returned list. Preserve nested lists and null fields. |
| `input.resultsFrom(channel, String... columns)` | Delegate to `fromKeyedTuples` using only the input dimensions. Never subscribe to input rows or join input columns implicitly. |

**Checks.** Run the relation suite. Cover empty channels, value channels, duplicate keys, zero columns, a key-only round trip, missing versus null, wrong tuple arity, raw map keys, wrong dimensions and attempts to mutate owned structures. Test that one build key can produce two tool rows from a single output channel. Reject overlapping join columns even for empty inputs. Verify that changing a supplied name collection cannot change the schema or tuple mapping, and that merging preserves both input rows and the identity of nested payloads.

### R3 — Transform columns and dimensions

**Scope.** Relation, internal row/schema helpers and relation tests.

- `select(String...)`, `remove(String...)` and `rename(Map)` operate on whole columns. `select()` keeps all keys and multiplicities with zero columns. Apply renames simultaneously, allowing swaps and rejecting collisions.
- `extend(name, value)` adds a new column. `replace(name, value)` requires an existing column. `extendDimension(name, label)`, `removeDimensions(String...)` and `renameDimensions(Map)` change the key schema. Dropping dimensions can introduce repeated keys.
- Where a single value is computed, accept a constant or a closure over the full original row. Only the outer closure is evaluated. A closure can return another closure as data. `where` accepts a predicate. Avoid path interpretation, expression wrappers, assignment filters, `fix` and `attach`.

**Checks.** Run the relation suite. Test both directions of key/value access, swaps, collisions, empty-schema transformations, zero-column multiplicity and untouched original rows.

### R4 — Expand collections and unnest one column

Implement `expand(name, items)` for a new column and `expandDimension(name, items)` for a new dimension. Accept a collection or a row closure returning one. `unnest(column)` expands an existing collection column in place. Preserve other fields. An empty collection gives zero rows. Repeated items and labels survive.

**Checks.** Run the relation suite. Test literal and computed collections, duplicates, empty expansions, unchanged keys for value expansion, and invalid collection input. Defer multi-column unnesting and nested relations.

### R5 — Group, look up and verify join contracts

| Operation | Required behavior |
| --- | --- |
| `group()` | One output per observed full key. Collect every column into a list. Keep the lists aligned within a group. Order is unspecified. |
| `join(right)` | Inner join on all shared dimensions. Preserve every matching pair. Disjoint dimensions give a Cartesian product. |
| `joinExact(right)` | Same dimensions, exactly one row on each side per key. Fail for unmatched or duplicate keys on either side. |
| `lookup(right)` | Right dimensions are a subset of the left. Require globally unique right keys and a match for every left row. Repeated left keys and unused right keys are allowed. |
| `mix(other)` | Equal dimension and column sets. Interleave without deduplicating. |

All three joins require disjoint value columns, even on empty relations. Check schema compatibility before subscription. For lookup, indexing a small right relation is acceptable. Keep the left side streaming.

**Checks.** Run the relation suite. Include 2 × 3 matches, partial overlap, empty inputs, unused duplicate lookup keys, missing matches, and exact-join failures in both directions. Check grouped pairs together, including zero-column rows. Exercise asynchronous failures in separate failing runs and assert the intended diagnostic.

## P1 — Build experiment parameters from effective groups

**Scope.** Keep `lib/experiment/ExperimentFile.groovy` for path resolution and safe YAML loading. Add `ExperimentSpec` and an internal reference representation in that package, with `tests/experiment_spec.nf`. Preserve the legacy parser until the workflows move.

```groovy
def spec = experiment.ExperimentSpec.read(path)
def graph = spec.parameters('graph')
def build = spec.optionalParameters('build',
    defaults: sourceDefaults, overrides: [threads: threads])
```

- Expose `name`, construction from a document map, `read(Path)`, `parameters` and `optionalParameters`. A required group must exist even with defaults. An optional group requires explicit defaults. Keep dimensions private. No `stages` alias or workflow-supplied references.
- Accept `name`, `dimensions` and `parameters`. A dimension is a label-to-value map or a list whose entries are both labels and values. Keep parsed labels unchanged. Permit empty domains. Reject duplicate labels in a declared domain using key equality. This differs from expansion of a relation, which permits repeats.
- Eagerly parse whole-value references such as `${trial}` and `${trial.options.seed}` in supplied parameter groups. Check syntax even in unused groups. Dimension choices, workflow defaults and overrides are literal data. Resolve only surviving references.
- Overlay defaults, then the supplied group, then overrides. Recurse only when both sides are maps. A reference, list, scalar or explicit null replaces the lower layer as a whole, including at the root. Distinguish an absent layer from explicit null.
- Start at `Relation.unit()`. Discover distinct referenced dimensions after overlay and expand each once. Resolve the effective template once per key with `CollectionUtils`. Return one column named after the group, for any root type. A group without references produces one row.

**Checks.** Run the relation suite and `nextflow run tests/experiment_spec.nf`. Include missing versus null, nested and root references, list and map domains, literal replacements containing reference-like text, repeated references, a masked dimension, malformed syntax, an empty surviving domain and renamed file dimensions. Check that overriding the last reference removes its dimension.

## SQL tasks

The new writer lives under `lib/sql` and `subworkflows/sql/write_database.nf`. Keep the older `lib/database` path available to the unmigrated workflows.

### S1 — Settle SQL conversion

Update `ColumnType` and add direct encoder cases to `tests/sql_declarations.nf`. Retain existing scalar storage and SQL quoting.

| Type | Input and storage |
| --- | --- |
| `integer` | Integral JVM types and signed 64-bit representable BigInteger. No parsing or fractional truncation. |
| `real` | Number whose double conversion is finite. |
| `boolean` | Boolean only, encoded as 0 or 1. |
| `text` | String only. Convert paths, UUIDs and interpolated GStrings explicitly in the workflow. |
| `json` | Delegate to Groovy JsonOutput, including scalars. Strings are JSON strings. No compatibility traversal or raw JSON mode. |

Handle root null before encoding. A nullable column stores SQL NULL, a required column fails, and nested nulls use Groovy JSON semantics. Supply data suitable for serialization, since Groovy can execute nested closures. Keep serialization concerns out of keys and the parser.

**Checks.** Run the SQL suite. Include integer bounds, fractional values, nonfinite doubles, false versus the string 'false', GString, JSON scalars, nested nulls and required versus nullable values.

### S2 — Move the SQL producer and consumer to the same record contract

Change the connected interfaces together. Port all four `tests/sql_*.nf` files in this commit. For a consistent change, work through steps 1–4, then 5–7, then run all checks. The current writer calls legacy tuple projection and the renderer reads `reference.target`. Check both call sites when removing those interfaces.

1. In `Database` and `Table`, accept one new Relation per table. Workflows construct the complete source explicitly. Keep name, reserved column, unique constraint, registration and DAG checks. Declaration must leave channels untouched.
2. Keep the typed column methods and `nullable` option. Support `.integer('seed')`, `.integer('seed', 42)` and `.integer('seed') { r -> r['options'].seed }`. Validate a direct source column immediately. Normalize all three to closures once. Explicit null is a constant. `ColumnDefinition.extract` evaluates one projection and handles nullability and encoding with the table and column in diagnostics.
3. Store references as column name → parent Table. Require parent dimensions to be a subset at declaration. Remove explicit parent key expressions, `ReferenceDefinition` and expression getters. Adapt `Sql.groovy` to read the parent directly.
4. Add an internal immutable `ProjectedRow` with table name, DimensionKey and encoded fields. `Table.records()` uses `source.toChannel` to project each arriving row independently of other tables. Keep parent resolution out of the record.
5. Key each `TableIndex` directly by DimensionKey. Reserve an ID on first use, reject a second definition even on an unreferenced table and reject unresolved reservations at completion. The index can trust key shape. A dimensionless table can contain at most one row.
6. In `SqlGenerator.insert(record)`, define the row and resolve each parent with `record.key.select(parent.source.dimensions)`. Serialize `record.key.asMap()` to `dimension_choices` for inspection only. Different keys can have identical JSON. IDs are local to a database write.
7. In `subworkflows/sql/write_database.nf`, mix `table.records()` channels and use **one consumer** for ID allocation and inserts. Preserve header, streamed inserts, completion validation, deferred foreign keys and final COMMIT, including empty inputs. Retain the replayable SQL and `modules/create_sqlite.nf`.

**Checks.** Run the SQL and relation suites. Force child-first arrival, duplicate definitions, missing targets, invalid dimensions, cycles, direct-column errors and empty tables. Check that keys containing integer 1 and long 1 remain distinct despite identical JSON. Replay the emitted script in a fresh SQLite database and verify foreign keys and logical results.

### S3 — Prove the full path without native programs

Add `tests/experiment_database.nf` with a small Nextflow integration fixture and a Python SQLite assertion step. Run it with `nextflow run tests/experiment_database.nf` plus the P1 and SQL checks. Exercise `ExperimentSpec`, keyed output registration, relational joins and grouping, association tables and `WRITE_DATABASE` together. Use local synthetic results. Keep this independent of executable revisions and later sampling policy.

**Acceptance example.** One repetition, two member runs and nested sizes 1 and 2 give two ensembles and three membership rows. Preserve the membership relation before removing the member dimension. Reference both parents by key projection. Replay the SQL, check the exact membership pairs and require an empty `PRAGMA foreign_key_check`. Repeat with renamed YAML dimensions. Compare logical relationships independently of ID assignment and emission order.

## Workflow rollout

These are proposed milestones. Refine them into individual commits when the workflow design is discussed. Keep the earlier implementation tasks independent of these decisions.

| ID | Scope | Acceptance focus |
| --- | --- | --- |
| W1 | Shared process and subworkflow interfaces | Opaque keys pass through unchanged. Graph outputs carry file and statistics. Build outputs may repeat a key per tool. Parse a partition RESULT once. Keep existing consumers runnable. |
| W2 | `bench_mt_kahypar.nf` | First end-to-end migration. Preserve the four combinations of two block counts and two seeds in the example. |
| W3 | `bench_region_filter_integration.nf` and `bench_bfs_region_filter.nf`, separately | Retain BFS extraction. Verify graph, build, extraction and filter ancestry. Keep measurements associated with the correct filter output. |
| W4 | `bench_guided_coarsening.nf` | Reuse builds and region outputs. Verify region seed and margin combinations. |
| W5 | `bench_edge_consensus.nf` and NaturalCuts wrappers | Separate detection, direct counting, path-aware counting and selection by file interface. Verify executable compatibility and the agreed control design. |
| W6 | Retire unused infrastructure | Search all consumers, including tests and visualization workflows. Remove remaining legacy packages and obsolete loaders only once their consumers are migrated. Update examples and documentation, then retire the migration pointer. |

### Workflow rules and pending decisions

- Use one Nextflow process per CLI file interface. Processes and subworkflows consume and return keyed tuples. Workflows own relational composition. Only name dimensions the workflow itself created.
- Import independent results with `input.resultsFrom(PROCESS.out.result, 'result')`. Join the input back explicitly only where needed. A table requiring strict one-to-one completion can use `joinExact`.
- Retain the relation of ensemble memberships before grouping. One count result belongs to an ensemble and a method. One selection belongs to a count result and a threshold. Deduplicate integer thresholds while recording requested fractions.
- Keep guided and baseline runs in separate tables. A baseline measurement belongs to a baseline run **and** a selection. Compare through both parents. A shared baseline is one observation.
- **Open for W1–W5.** Decide sampling validation and the boundaries of shared subworkflows. Compare the old metadata-loaded `ignore` control with an independent no-metadata run under matching conditions before changing the experimental interpretation. Preserve the distinction in results.
- **Native verification for W5.** The current `718df6d` pin predates the new occurrence commands. Verify the selected Mt-KaHyPar revision, build and CLI together. Test the observations header, count-first rows, headerless edge selections and empty selections against the real tools.
- **Study reference.** With two repetitions, four members, sizes 1/2/4 and fractions 0/.25/.5/.75/1, expect eight edge runs, six ensembles and fourteen memberships. Each method adds six counts and fourteen selections. The two-method prototype used one shared baseline, 28 baseline measurements and 28 guided runs for one guidance policy. These fixture counts establish orchestration behavior only.
- Keep caching policy, CommandBuilder refactoring and unrelated C++ documentation outside the migration tasks.

## Checks

Run from the repository root with Nextflow on PATH and Python 3 with sqlite3. The root config includes the ignored `machine.config`. If absent, an empty local file suffices for the self-contained tests. Preserve any existing machine settings.

**Relation suite.** Run these from R1 onward until legacy cleanup. R2 replaces the traversal test. Keep the two process commands consecutive and look for `Cached process` on the second run. Resume here checks serialization only.

```bash
nextflow run tests/rows.nf
nextflow run tests/relations.nf
nextflow run tests/legacy/relations.nf
nextflow run tests/dimension_key_process.nf
nextflow run tests/dimension_key_process.nf -resume
if test -f tests/values.nf
then
    nextflow run tests/values.nf
else
    nextflow run tests/collection_utils.nf
fi
```

**SQL suite.** The last command protects the older writer during migration.

```bash
nextflow run tests/sql_declarations.nf
nextflow run tests/sql_table_index.nf
nextflow run tests/sql_generator.nf
nextflow run tests/sql_write_database.nf
nextflow run tests/stage_database.nf
```

**Workflow checks.** Preview checks workflow construction only. For a migrated benchmark, also exercise its output and adapt `tests/check_benchmark_examples.py` with the schema change. Preserve checks for unmigrated examples. The native `tests/natural_cuts.nf` additionally needs `--executable /path/to/NaturalCuts`.

```bash
nextflow run tests/managed_flags.nf
nextflow run tests/result_rows.nf
nextflow run tests/edge_occurrences.nf
python3 tests/test_extract_bfs.py
nextflow run workflows/bench_mt_kahypar.nf -preview --experiment mt-kahypar.yaml
nextflow run workflows/bench_region_filter_integration.nf -preview --experiment region-filter-integration.yaml
nextflow run workflows/bench_bfs_region_filter.nf -preview --experiment bfs-region-filter.yaml
nextflow run workflows/bench_guided_coarsening.nf -preview --experiment guided-coarsening.yaml
nextflow run workflows/bench_edge_consensus.nf -preview --experiment edge-consensus.yaml
```

## Verification log

- **Baseline at `63992ea`** — Nextflow 26.10.4 with Java 21 passed all 13 self-contained Nextflow tests above, including `tests/values.nf`, plus a cached key round trip. All three Python BFS tests and five previews passed. No native build, benchmark execution or external example database check was performed for this baseline.
- **R1** — Removed label normalization and `relation.Choices`. All six relation suite invocations passed on Nextflow 26.10.4 with Java 21. The resumed `PASS_KEY` task was cached and preserved the null label and decimal scale. No R1 checks skipped or outstanding.
