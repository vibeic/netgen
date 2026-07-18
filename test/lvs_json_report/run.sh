#!/bin/bash
#
# Regression: structured (JSON) LVS report -- vibeic fork enhancement E1.
#
# netgen was text-only for the verdict: downstream tooling had to regex-scrape
# the "Final result:" line, the ROOT of the false-PASS-by-misparse class that
# the earlier verdict fixes (property-error text, portless guard) had to patch
# one string at a time.  E1 adds an authoritative machine verdict to the JSON
# output: the top-level object now carries
#   { "verdict": match|mismatch|unknown, "verdict_reason": ...,
#     "summary": { devices/nets/unmatched_* counts, property_error_count, ... },
#     "cells": [ per-cell detail ] }
# The verdict is taken from netgen's OWN verify() numeric result (never from
# parsing the text), so a mismatch can never be mis-read as a PASS.
#
# GATE (FAIL->PASS + proven-negative, no false-match leak):
#   (a) MATCH        : identical netlists          => verdict "match", counts correct.
#   (b) MISMATCH     : one device corrupted        => verdict "mismatch", names the
#                      discrepancy (unmatched device) -- NOT a false match.
#   (c) PROPERTY-ERR : W beyond tolerance          => verdict "mismatch",
#                      property_error_count > 0     -- NOT a bare "match".
# It also asserts the emitted file is valid JSON conforming to the E1 schema,
# and that the JSON verdict AGREES with the human "Final result:" text.
#
# chip/PDK-AGNOSTIC; generic device model names only (NDA-clean).
#
# Usage:  ./run.sh [NETGEN_BIN]     (must be the PATCHED netgen)
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
NETGEN_BIN="${1:-${NETGEN:-netgen}}"
PYTHON="${PYTHON:-python3}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$HERE"/*.spice "$HERE"/setup.tcl "$HERE"/validate.py "$WORK"/
cd "$WORK" || exit 2

fail() { echo "FAIL: $1"; exit 1; }

run_lvs() {   # <lay> <tag>
   "$NETGEN_BIN" -batch lvs "sch.spice inv" "$1 inv" setup.tcl "$2.out" -json \
      >"$2.runlog" 2>&1
}

# text-verdict helpers (regression: the JSON must agree with the text line)
text_match()    { grep -qiE "Final result:.*match uniquely" "$1" && \
                  ! grep -qiE "do NOT match" "$1"; }
text_mismatch() { grep -qiE "Final result:.*(do NOT match|failed)" "$1"; }

# ---- (a) MATCH -------------------------------------------------------------
run_lvs lay_good.spice good
[ -f good.json ] || fail "MATCH case produced no JSON report"
text_match good.out || fail "MATCH case: text 'Final result:' is not a clean match"
"$PYTHON" validate.py good.json \
   "verdict==match" \
   "summary.devices.ckt1==2" "summary.devices.ckt2==2" \
   "summary.nets.ckt1==4" "summary.nets.ckt2==4" \
   "summary.unmatched_devices.ckt1==0" "summary.unmatched_devices.ckt2==0" \
   "summary.property_error_count==0" \
   || fail "MATCH case: JSON schema/verdict/counts assertion failed"
echo "MATCH        : verdict=match, devices 2/2, nets 4/4  [JSON == text]"

# ---- (b) PROVEN-NEGATIVE: device corruption => MISMATCH --------------------
run_lvs lay_devbad.spice devbad
[ -f devbad.json ] || fail "MISMATCH case produced no JSON report"
text_mismatch devbad.out || fail "MISMATCH case: text 'Final result:' is not a mismatch"
# Must NOT be a false match, and must NAME the discrepancy (unmatched device).
"$PYTHON" validate.py devbad.json \
   "verdict==mismatch" \
   "summary.unmatched_devices.ckt2>0" \
   || fail "MISMATCH case: JSON did not report a mismatch that names the discrepancy"
if "$PYTHON" validate.py devbad.json "verdict==match" >/dev/null 2>&1; then
   fail "MISMATCH case: JSON verdict is 'match' -- FALSE-MATCH LEAK!"
fi
echo "MISMATCH     : verdict=mismatch, unmatched device named  [no false-match leak]"

# ---- (c) PROPERTY ERROR => MISMATCH (not a bare match) ---------------------
run_lvs lay_propbad.spice propbad
[ -f propbad.json ] || fail "PROPERTY case produced no JSON report"
text_mismatch propbad.out || fail "PROPERTY case: text 'Final result:' is not a mismatch"
"$PYTHON" validate.py propbad.json \
   "verdict==mismatch" \
   "summary.property_error_count>0" \
   || fail "PROPERTY case: JSON did not reflect the property error as a mismatch"
if "$PYTHON" validate.py propbad.json "verdict==match" >/dev/null 2>&1; then
   fail "PROPERTY case: JSON verdict is 'match' despite a property error -- LEAK!"
fi
echo "PROPERTY-ERR : verdict=mismatch, property_error_count>0  [not a bare match]"

echo "PASS: structured JSON LVS report -- match / mismatch / property verdicts"
echo "      are emitted as an authoritative machine field (no text scrape)."
exit 0
