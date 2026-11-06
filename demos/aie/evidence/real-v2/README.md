# Real PBMC evidence after the preparation rewrite

This run repeats the [earlier experiment](../real/README.md) on the same BAM bytes after `sql/prepare_evidence.sql` was rewritten. `input-hashes.txt` matches `../real/derived-input-hashes.txt`. The earlier receipts are unchanged.

`raw.tsv` has the current SQL and `old-sql-raw.tsv` has the previous SQL (`source/sql/prepare_evidence.old.sql`). Each has 144 CLI measurements, and all 288 pass the declared budgets. Both ran on the same day and host with the same DuckDB CLI, Gravlax binary and extension, so Gravlax was measured twice. `raw.tsv` was measured at the final SQL, after one unused column left the scan. `runtime-artifact-hashes.txt` identifies them; the extension is Rduckhts 2.0.2.9000.0.1.1. Runs were serialized, pinned with `taskset -c 8-15` and run at `nice -n -15`. Source and derived BAMs were on tmpfs and prepared states on the local filesystem.

Each BAM had a `.bai` beside it. `noindex.tsv` repeats 4M preparation with no index, using GNU time for elapsed seconds and peak RSS.

`admission/` holds samtools/awk reference and product outputs for the full-chr1 and 3 Mb raw-label queries on the 4M input. Both `.diff` files are empty.

## Preparation profile

A diagnostic on the 4M input at four threads, on the same host. These are single runs, separate from the measurements above.

| Step | Seconds |
|---|---:|
| Previous SQL, whole script | 13.7 |
| Previous SQL, `observations` statement | 8.2 |
| Previous SQL, CIGAR token table | 0.34 |
| Scan `POS` only | 0.30 |
| Scan `UR` and `UB` as named columns | 0.52 |
| Scan `UR` through the `AUXILIARY_TAGS` map | 2.04 |
| Write a lean table, insertion order preserved | 3.80 |
| Write the same table, insertion order not preserved | 1.93 |

Different count meanings still prevent an equal-output speedup claim against Gravlax. `SHA256SUMS` covers every file here except itself.
