-- Caller sets bam_path, sample_id and umi_tag (UR or UB); open a new DuckDB cache.
SELECT CASE WHEN getvariable('umi_tag') IN ('UR','UB') THEN true
            ELSE error('umi_tag must be UR or UB') END;
CREATE TABLE evidence_policy AS
SELECT getvariable('sample_id')::VARCHAR AS sample_id,
       getvariable('bam_path')::VARCHAR AS source_bam,
       getvariable('umi_tag')::VARCHAR AS umi_tag,
       'CB'::VARCHAR AS cell_tag,
       'exact labels; overlap-connected primary spans'::VARCHAR AS count_policy;
-- One narrow pass over the BAM. Named tags avoid a per-record tag map. FILE_OFFSET is the
-- record's BGZF position, so it identifies the record and points back to the authoritative
-- BAM: read names, CIGARs and unselected tags stay there and aie_source_record() fetches them.
SET preserve_insertion_order=false;
CREATE TEMP TABLE scan AS
SELECT FILE_OFFSET AS alignment_id,
       FLAG::UINTEGER AS flag, RNAME AS contig,
       POS::BIGINT AS ref_start, POS::BIGINT+cigar_reference_length(CIGAR)-1 AS ref_end,
       MAPQ AS mapq, NH AS nh, HI AS hi, CB AS cell_id, CR AS raw_cell_id,
       UR AS raw_umi, UB AS corrected_umi,
       CASE getvariable('umi_tag') WHEN 'UR' THEN UR ELSE UB END AS umi,
       (FLAG & 16) != 0 AS reverse,
       (FLAG & 2308) = 0 AS primary_mapped,
       CASE WHEN cigar_has_op(CIGAR,'N') THEN CIGAR END AS spliced_cigar
FROM read_bam(getvariable('bam_path'), standard_tags := TRUE, auxiliary_tags := ['UR','UB']);
SELECT CASE WHEN count(*)=count(alignment_id) THEN true
            ELSE error('prepare_evidence needs a BGZF BAM: FILE_OFFSET is NULL') END
FROM scan;
CREATE TABLE observations AS
SELECT alignment_id,flag,contig,ref_start,ref_end,mapq,nh,hi,reverse,primary_mapped FROM scan;
CREATE TABLE junctions AS
WITH lists AS (
  SELECT alignment_id,ref_start,regexp_extract_all(spliced_cigar,'[0-9]+[MIDNSHP=X]') AS ops
  FROM scan WHERE spliced_cigar IS NOT NULL
), ordered AS (
  SELECT alignment_id,ref_start,generate_subscripts(ops,1) AS op_i,unnest(ops) AS token
  FROM lists
), tokens AS (
  SELECT *,right(token,1) AS op,left(token,length(token)-1)::BIGINT AS op_length
  FROM ordered
), positioned AS (
  SELECT *,ref_start-1+coalesce(sum(CASE WHEN op IN ('M','D','N','=','X') THEN op_length ELSE 0 END)
    OVER (PARTITION BY alignment_id ORDER BY op_i ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING),0) AS donor
  FROM tokens
)
SELECT alignment_id,donor,donor+op_length AS acceptor FROM positioned WHERE op='N';
-- Serving tables keep their sort order, which is what makes region lookups selective.
SET preserve_insertion_order=true;
CREATE TABLE counting_reads AS
WITH eligible AS (
  SELECT alignment_id,cell_id,umi,contig,reverse,ref_start,ref_end,nh
  FROM scan
  WHERE primary_mapped AND cell_id IS NOT NULL AND cell_id<>'' AND umi IS NOT NULL AND umi<>''
    AND ref_end>=ref_start
), previous AS (
  SELECT *,
         max(ref_end) OVER (PARTITION BY cell_id,umi,contig,reverse
           ORDER BY ref_start,ref_end,alignment_id ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prior_end
  FROM eligible
)
-- A family is named by the alignment that opens it.
SELECT alignment_id,cell_id,umi,contig,reverse,ref_start,ref_end,nh,
       last_value(CASE WHEN prior_end IS NULL OR ref_start>prior_end THEN alignment_id END IGNORE NULLS)
         OVER (PARTITION BY cell_id,umi,contig,reverse ORDER BY ref_start,ref_end,alignment_id) AS family_id
FROM previous
ORDER BY contig,ref_start;
CREATE TABLE families AS
SELECT family_id,any_value(cell_id) AS cell_id,any_value(umi) AS umi,any_value(contig) AS contig,
       any_value(reverse) AS reverse,min(ref_start) AS ref_start,max(ref_end) AS ref_end,
       count(*) AS alignment_count
FROM counting_reads
GROUP BY family_id
ORDER BY contig,ref_start;
CREATE TABLE family_junctions AS
SELECT DISTINCT o.family_id,o.contig,j.donor,j.acceptor
FROM counting_reads o JOIN junctions j USING(alignment_id)
ORDER BY contig,donor,acceptor;
CREATE VIEW family_members AS SELECT alignment_id,family_id FROM counting_reads;
CREATE VIEW geometry AS
SELECT alignment_id,ref_start,ref_end FROM observations WHERE ref_end>=ref_start;
CREATE TABLE evidence_audit AS
SELECT count(*) AS source_records,
       count(*) FILTER (WHERE NOT primary_mapped) AS nonprimary_or_unmapped,
       count(*) FILTER (WHERE primary_mapped AND (cell_id IS NULL OR cell_id='')) AS missing_cell,
       count(*) FILTER (WHERE primary_mapped AND (umi IS NULL OR umi='')) AS missing_selected_umi,
       count(*) FILTER (WHERE primary_mapped AND nh>1) AS ambiguous_primary_placements,
       count(*) FILTER (WHERE raw_umi<>corrected_umi) AS raw_corrected_umi_disagreements
FROM scan;
DROP TABLE scan;
-- Needs the DuckHTS extension; the count macros below do not.
CREATE MACRO aie_source_record(bam,id) AS TABLE
SELECT * FROM read_bam(bam, standard_tags := TRUE, auxiliary_tags := TRUE) WHERE FILE_OFFSET=id;
CREATE MACRO aie_region_labels(chr,lo,hi) AS TABLE
SELECT p.sample_id,o.cell_id,count(DISTINCT o.umi) AS umi_label_count
FROM counting_reads o CROSS JOIN evidence_policy p
WHERE o.contig=chr AND o.ref_start<=hi AND o.ref_end>=lo
GROUP BY p.sample_id,o.cell_id ORDER BY p.sample_id,o.cell_id;
CREATE MACRO aie_region_families(chr,lo,hi) AS TABLE
SELECT p.sample_id,f.cell_id,count(*) AS evidence_family_count
FROM families f CROSS JOIN evidence_policy p
WHERE f.contig=chr AND f.ref_start<=hi AND f.ref_end>=lo
GROUP BY p.sample_id,f.cell_id ORDER BY p.sample_id,f.cell_id;
CREATE MACRO aie_junction_labels(chr,d,a) AS TABLE
SELECT p.sample_id,o.cell_id,count(DISTINCT o.umi) AS umi_label_count
FROM counting_reads o JOIN junctions j USING(alignment_id) CROSS JOIN evidence_policy p
WHERE o.contig=chr AND j.donor=d AND j.acceptor=a
GROUP BY p.sample_id,o.cell_id ORDER BY p.sample_id,o.cell_id;
CREATE MACRO aie_junction_families(chr,d,a) AS TABLE
SELECT p.sample_id,f.cell_id,count(DISTINCT f.family_id) AS evidence_family_count
FROM families f JOIN family_junctions j USING(family_id) CROSS JOIN evidence_policy p
WHERE j.contig=chr AND j.donor=d AND j.acceptor=a
GROUP BY p.sample_id,f.cell_id ORDER BY p.sample_id,f.cell_id;
CHECKPOINT;
