
<!-- README.md is generated from README.Rmd. Edit this file and render it with
     Rscript -e 'rmarkdown::render("README.Rmd")'. -->

# duckseq

duckseq rebuilds genomics tools from standard formats,
[DuckDB](https://duckdb.org) SQL over
[DuckHTS](https://github.com/RGenomicsETL/duckhts) (`2.1.0`, community
extension) and [DuckVEP](https://github.com/RGenomicsETL/DuckVEP)
(`2.0.0`, community extension) and, where SQL is not enough, a small
native kernel. Each demo checks its output against the original and
reports where the original still wins.

**Site and reports: <https://rgenomicsetl.github.io/duckseq/>**

<figure>
<img src="site/assets/overview.svg"
alt="For each demo, standard files go through readers and SQL to outputs. peakwhere reads GFF3, GTF and BED with DuckHTS; AIE reads BAM and GTF; LDZip reads PLINK 2 text with read_csv." />
<figcaption aria-hidden="true">For each demo, standard files go through
readers and SQL to outputs. peakwhere reads GFF3, GTF and BED with
DuckHTS; AIE reads BAM and GTF; LDZip reads PLINK 2 text with
read_csv.</figcaption>
</figure>

## Results

Each result holds for the workload and machine in its report.

| Demo                                                                                                                                                                                                                                                                       | Original                                   | Established                                                                                                                                                                                                                                                                                                                                         | Not established                                                                                                                                                                                                                            |
|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|--------------------------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| [peakwhere](https://rgenomicsetl.github.io/duckseq/peakwhere/) ([report](https://rgenomicsetl.github.io/duckseq/peakwhere/performance/))                                                                                                                                   | peakwhere, PeakPeek; ChIPseeker for timing | 7,220 mouse peaks: output matches a base-R oracle exactly. 0.37 s against ChIPseeker’s 2.78 s, and 335 against 1,198 MiB.                                                                                                                                                                                                                           | Not an equal-output speedup: ChIPseeker has different category rules and also finds the nearest transcript. On the larger workload DuckDB is faster but uses more memory, and the oracle timed out. No mutation checks or 1×/2×/4× ladder. |
| [AIE](https://rgenomicsetl.github.io/duckseq/aie/)                                                                                                                                                                                                                         | Gravlax AIE 0.2.3                          | Region and junction counts with overlap families, checked by an independent oracle and five mutants. 4M real PBMC records at four threads: prepared in 4.30 s against 5.23 s.                                                                                                                                                                       | Not an equal-output speedup: the counts mean different things. Gravlax wins at one thread (8.53 s against 10.03 s), on memory (half) and on size (6.9 against 144 MiB). No whole-cohort or multimapper run.                                |
| [LDZip](https://rgenomicsetl.github.io/duckseq/ldzip/)                                                                                                                                                                                                                     | LDZip, LDZipMatrix                         | Exact 8-bit and 16-bit matrices on nested chr20 regions, six mutation checks, and keys that accept the `CHROM:POS` IDs LDZip rejects.                                                                                                                                                                                                               | Not an equal-output speedup: LDZip wins dense extraction (107 ms against 189 ms) and builds with 20 to 35 times less memory. Pair timings need a corrected rerun. No compressed LDZip reader on DuckDB, no full-chromosome run.            |
| [DuckVEP](https://rgenomicsetl.github.io/duckseq/duckvep/) ([vep-rs report](https://github.com/RGenomicsETL/DuckVEP/blob/main/benchmarks/benchmark_duckvep_vep_rs.md), [conformance](https://github.com/RGenomicsETL/DuckVEP/blob/main/benchmarks/duckvep_conformance.md)) | Ensembl VEP 116.3, vep-rs 1.1.0            | 11 VEP 116.3 differential campaigns (2.27M+ variants, 0 discordant), 1,510 ASan OOM fault injections, 1,000 Mutalyzer HGVS fuzz checks. HG002 4-core: 1.50 s in-DB count and 6.67 s compact Parquet (`preserve_insertion_order=false`) against vep-rs 22.39 s Parquet; 0.27 GiB peak RSS in per-contig mode (512 MB limit) against vep-rs 0.82 GiB. | vep-rs ships 31+ built-in Rust plugins + C-ABI and finishes faster on single-core cold TSV (23.2 s against DuckVEP’s 33.7 s whole-genome `:memory:` rich Parquet). ~194 rare RefSeq RNA-edit edge rows remain tracked in `ERRATA.md`.      |

A demo is complete when it has exact parity on the original’s own data,
mutation checks, 1×/2×/4× measurements with budgets declared first, and
a table of where the original still wins. Not every demo has all four
yet: see the column above.

## Measurements

<figure>
<img src="site/assets/charts/peakwhere-latency.svg"
alt="peakwhere analysis time on W1 and W2, DuckDB against ChIPseeker" />
<figcaption aria-hidden="true">peakwhere analysis time on W1 and W2,
DuckDB against ChIPseeker</figcaption>
</figure>

[peakwhere performance
report](demos/peakwhere/benchmarks/performance.md)

<figure>
<img src="site/assets/charts/aie-real-prepare-t4-latency.svg"
alt="AIE preparation time on real 1M, 2M and 4M PBMC inputs at four threads, SQL against Gravlax" />
<figcaption aria-hidden="true">AIE preparation time on real 1M, 2M and
4M PBMC inputs at four threads, SQL against Gravlax</figcaption>
</figure>

[AIE product report](demos/aie/PRODUCT_REPORT.md)

<figure>
<img src="site/assets/charts/ld-native-16b-t1-latency.svg"
alt="LDZip dense 16-bit matrix construction on one thread: built-in SQL, DuckTinyCC and LDZip" />
<figcaption aria-hidden="true">LDZip dense 16-bit matrix construction on
one thread: built-in SQL, DuckTinyCC and LDZip</figcaption>
</figure>

[Native LD matrix measurements](demos/ldzip/NATIVE_REPORT.md)

## Run a demo

peakwhere runs in the browser, and files stay on your computer:

``` sh
cd demos/peakwhere
npm ci
npm run stage && npm run stage:peek && npm run vendor
npm run serve
npm test
```

AIE needs Rust, R, samtools, jq, curl and unzip:

``` sh
cd demos/aie
./setup.sh
./test.sh
./mutation_test.sh
./check_evidence.sh
./prepare_evidence.sh /path/to/input.bam work/input.duckdb sample UR 4
```

LDZip needs R, a C++ toolchain, `make`, `curl` and `unzip`:

``` sh
cd demos/ldzip
./setup.sh --no-data
./test.sh
```

DuckVEP needs DuckDB 2.0
(`INSTALL duckvep FROM community; LOAD duckvep;`):

``` sh
cd demos/duckvep
./test.sh
```

## Licensing

GPL-2.0-or-later. `demos/peakwhere` keeps its MIT licence. Gravlax is
BSD-3-Clause and is built from its pinned source, not vendored.
