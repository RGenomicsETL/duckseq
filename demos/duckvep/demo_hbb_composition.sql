-- End-to-end DuckVEP 2.0.0 SQL composition demo:
-- single-variant CSQ + HGVS + NMD, QUALIFY --pick, phased haplotypes, and native BGZF COPY FORMAT csq.

CREATE OR REPLACE TABLE demo_regions AS
  SELECT 0::UINTEGER AS seq_region, 1000::UBIGINT AS sequence_length, '11' AS seq_region_name;

CREATE OR REPLACE TABLE demo_tx AS
  SELECT 0::UINTEGER AS transcript_index, 0::UINTEGER AS seq_region,
         100::UBIGINT AS transcript_start, 132::UBIGINT AS transcript_end,
         1::TINYINT AS strand, 0::UINTEGER AS gene_index,
         3::UBIGINT AS transcript_flags,
         100::UBIGINT AS cds_start, 132::UBIGINT AS cds_end,
         'ATGGTGCATCTGACTCCTGAGGAGAAGTCTTAA'::BLOB AS cds_sequence,
         1::UTINYINT AS codon_table,
         ''::BLOB AS pre_cds_sequence, ''::BLOB AS post_cds_sequence;

CREATE OR REPLACE TABLE demo_exons AS
  SELECT 0::UINTEGER AS transcript_index, 100::UBIGINT AS exon_start, 132::UBIGINT AS exon_end,
         1::UBIGINT AS exon_cdna_start, 33::UBIGINT AS exon_cdna_end,
         0::TINYINT AS phase, 0::TINYINT AS end_phase;

SELECT * FROM duckvep_model_load('hbb_demo',
  'SELECT * FROM demo_regions',
  'SELECT * FROM demo_tx',
  'SELECT * FROM demo_exons',
  transcript_coverage_complete := TRUE);

CREATE OR REPLACE TABLE demo_events AS
  SELECT * FROM (VALUES
    (0::UBIGINT, 0::UINTEGER, 119::UBIGINT, 'A', 'T', NULL::UBIGINT, NULL::VARCHAR, NULL::VARCHAR, NULL::UINTEGER, NULL::UBIGINT),
    (1::UBIGINT, 0::UINTEGER, 118::UBIGINT, 'GA', 'AT', NULL::UBIGINT, NULL::VARCHAR, NULL::VARCHAR, NULL::UINTEGER, NULL::UBIGINT),
    (2::UBIGINT, 0::UINTEGER, 118::UBIGINT, 'GA', 'G', NULL::UBIGINT, NULL::VARCHAR, NULL::VARCHAR, NULL::UINTEGER, NULL::UBIGINT),
    (3::UBIGINT, 0::UINTEGER, 130::UBIGINT, 'TA', 'T', NULL::UBIGINT, NULL::VARCHAR, NULL::VARCHAR, NULL::UINTEGER, NULL::UBIGINT)
  ) t(event_index, seq_region, "position", reference, alternate, end_position, structural_type, copy_change, mate_seq_region, mate_position);

-- 1. Annotate + apply --pick (QUALIFY) and filter_vep (WHERE) in plain SQL
CREATE OR REPLACE TABLE annotated AS
SELECT '11' AS chrom,
       e."position"::BIGINT AS pos,
       e.reference AS ref,
       e.alternate AS alt,
       a.consequence,
       a.impact,
       a.transcript_hgvs,
       a.protein_hgvs,
       concat_ws('|', a.consequence, a.impact, coalesce(a.transcript_hgvs, ''), coalesce(a.protein_hgvs, '')) AS csq
FROM query(duckvep_annotate_sql('demo_events', 'hbb_demo', struct_pack(rich := true, hgvs := true))) a
JOIN demo_events e USING (event_index)
JOIN demo_tx t ON t.transcript_index = a.transcript_index
WHERE a.impact IN ('HIGH', 'MODERATE')
QUALIFY row_number() OVER (
  PARTITION BY a.event_index
  ORDER BY ((t.transcript_flags & 1) != 0) DESC,
           CASE a.impact WHEN 'HIGH' THEN 1 WHEN 'MODERATE' THEN 2 WHEN 'LOW' THEN 3 ELSE 4 END
) = 1
ORDER BY e.event_index;

SELECT pos, ref, alt, consequence, impact, transcript_hgvs, protein_hgvs FROM annotated;

-- 2. Phased whole-coding haplotype: two cis SNVs in the same codon (GAG -> ATG = Glu7Met)
CREATE OR REPLACE TABLE demo_calls AS
  SELECT * FROM (VALUES
    (0::UBIGINT, 0::UINTEGER, 118::UBIGINT, 'G', 'A', 1, 0::UINTEGER, 0, [1, 0], [true, true], 1::BIGINT),
    (1::UBIGINT, 0::UINTEGER, 119::UBIGINT, 'A', 'T', 1, 0::UINTEGER, 0, [1, 0], [true, true], 1::BIGINT)
  ) t(event_index, seq_region, "position", reference, alternate, alt_index, transcript_index, sample_index, alleles, phase_before, phase_set);

SELECT transcript_index, prediction_status, haplotype_consequences, haplotype_impact, protein, hgvsc, hgvsp
FROM duckvep_haplotypes('SELECT * FROM demo_calls', 'hbb_demo', hgvs := true);

-- 3. Native htslib BGZF VCF export via COPY ... (FORMAT csq)
COPY (
  SELECT chrom, pos, ref, alt, csq FROM annotated
) TO 'hbb_demo.annotated.vcf.gz' (
  FORMAT csq,
  CSQ_FORMAT 'Consequence|IMPACT|HGVSc|HGVSp',
  COMPRESSION 'bgzf'
);

-- 4. Verify BGZF magic bytes (1F8B0804) and round-trip decompressed CSQ records
SELECT hex(content[1:4]) = '1F8B0804' AS is_bgzf,
       octet_length(content) > 60 AS non_empty
FROM read_blob('hbb_demo.annotated.vcf.gz');

SELECT count(*) AS vcf_records
FROM read_csv('hbb_demo.annotated.vcf.gz',
  delim='\x01', header=false, quote='', escape='', auto_detect=false,
  columns={'line': 'VARCHAR'})
WHERE NOT starts_with(line, '#') AND line LIKE '%CSQ=%';
