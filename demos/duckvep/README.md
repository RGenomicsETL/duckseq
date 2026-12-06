# DuckVEP + DuckHTS SQL Composition Demo

This demo illustrates the [RGenomicsETL](https://github.com/RGenomicsETL) SQL composition thesis: reading variants with [DuckHTS](https://github.com/RGenomicsETL/duckhts) (`2.1.0`), annotating single-variant consequences, HGVSc/HGVSp, `ejc50` NMD, and phased whole-coding haplotypes with [DuckVEP](https://github.com/RGenomicsETL/DuckVEP) (`2.0.0`), filtering and picking transcripts in plain SQL (`WHERE` / `QUALIFY`), and writing a native htslib BGZF-compressed VCF directly with `COPY ... (FORMAT csq)`.

Both extensions install directly from the DuckDB community repository on DuckDB 2.0+:

```sql
INSTALL duckhts FROM community; LOAD duckhts;
INSTALL duckvep FROM community; LOAD duckvep;
```

## What the demo checks

[`demo_hbb_composition.sql`](demo_hbb_composition.sql) runs end-to-end in one DuckDB session with zero glue scripts:

1. **Transcript model & annotation:** loads a coding transcript model into DuckVEP and annotates an SNV (`c.20A>T`, `p.Glu7Val`), MNV (`c.19_20delinsAT`, `p.Glu7Met`), frameshift deletion (`c.19_20del`, `frameshift_variant`), and stop-loss deletion via `duckvep_annotate_sql(..., struct_pack(rich := true, hgvs := true))`.
2. **VEP CLI flags as plain SQL:** applies `QUALIFY row_number() OVER (PARTITION BY event_index ORDER BY ...) = 1` (replacing `--pick`) and `WHERE impact IN ('HIGH', 'MODERATE')` (replacing `filter_vep`).
3. **Phased whole-coding haplotypes:** calls `duckvep_haplotypes(...)` on two cis SNVs in the same codon (`GAG -> ATG`, `p.Glu7Met`) to compute the joint protein consequence and compound HGVSp.
4. **Native BGZF VCF export:** writes `hbb_demo.annotated.vcf.gz` via `COPY (...) TO 'hbb_demo.annotated.vcf.gz' (FORMAT csq, CSQ_FORMAT 'Consequence|IMPACT|HGVSc|HGVSp', COMPRESSION 'bgzf')`, verifies the native BGZF magic header (`1F8B0804`), and round-trips the decompressed `CSQ=` lines.

## Run locally

```sh
cd demos/duckvep
./test.sh
```

To test against a local DuckDB binary or extension build, pass `DUCKDB=/path/to/duckdb` and/or `DUCKVEP_EXT=/path/to/duckvep.duckdb_extension`.

## Benchmarks and conformance

Full whole-genome HG002 benchmarks against `vep-rs 1.1.0` (4-thread 1.50 s in-DB count, 6.67 s compact Parquet with `preserve_insertion_order = false`, 0.27 GiB per-contig peak RSS) and all 11 differential conformance campaigns against locked Ensembl VEP `116.3` (2.27M+ variants, 0 discordant) live in the [DuckVEP repository](https://github.com/RGenomicsETL/DuckVEP):

- [HG002 benchmark vs `vep-rs 1.1.0`](https://github.com/RGenomicsETL/DuckVEP/blob/main/benchmarks/benchmark_duckvep_vep_rs.md)
- [Ensembl VEP 116.3 conformance report](https://github.com/RGenomicsETL/DuckVEP/blob/main/benchmarks/duckvep_conformance.md)
- [Prebuilt Ensembl 116 models on Hugging Face](https://huggingface.co/datasets/RgenomicsETL/duckvep-models)
