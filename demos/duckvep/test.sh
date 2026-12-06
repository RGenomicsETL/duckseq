#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

DUCKDB_BIN="${DUCKDB:-duckdb}"
if [[ -n "${DUCKVEP_EXT:-}" ]]; then
  LOAD_SQL="LOAD '${DUCKVEP_EXT}';"
  EXTRA_FLAGS="-unsigned"
else
  LOAD_SQL="INSTALL duckvep FROM community; LOAD duckvep;"
  EXTRA_FLAGS=""
fi

TMP_OUT="$(mktemp)"
trap 'rm -f "$TMP_OUT" hbb_demo.annotated.vcf.gz' EXIT

{
  printf '%s\n' "$LOAD_SQL"
  cat demo_hbb_composition.sql
} | "$DUCKDB_BIN" $EXTRA_FLAGS -dark-mode -csv > "$TMP_OUT"

cat "$TMP_OUT"

grep -q 'missense_variant,MODERATE,c.20A>T,p.Glu7Val' "$TMP_OUT"
grep -q 'frameshift_variant,HIGH,' "$TMP_OUT"
grep -q 'p.Glu7Met' "$TMP_OUT"
grep -q 'true,true' "$TMP_OUT"
grep -q '^4$' "$TMP_OUT"

echo "PASS: demos/duckvep composition + BGZF COPY FORMAT csq verified."
