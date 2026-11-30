#!/bin/sh
# run_tests.sh - janet-json test suite. Runs from the repo root. Every file
# runs under strict when it is installed (a compiler warning fails the file),
# and under plain janet otherwise (the shared CI gate images carry no house
# tooling). Licence: AGPL-3.0.
set -e
if command -v strict >/dev/null 2>&1; then
  RUNNER=strict
else
  RUNNER=janet
fi
echo "runner: $RUNNER"
for f in \
  test/tree-contract.janet \
  test/public-surface.janet \
  test/parse-syntax.janet \
  test/parse-retention.janet \
  test/budget.janet \
  test/bits-totality.janet \
  test/canonical-fixpoint.janet \
  test/bounds-provenance.janet \
  test/value-stage.janet \
  test/encode-stage.janet \
  test/refusal-text.janet \
  test/smoke-020.janet \
  test/smoke-janet-json.janet \
  test/numeric-contract.janet \
  test/float-encode-cases.janet; do
  "$RUNNER" "$f"
done
echo "RESULT: pass"
