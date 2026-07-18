#!/bin/bash
#
# Regression: magnitude-ranked property-mismatch list -- vibeic fork D5.
#
# E1 already surfaces a property_error_count, but a count does not tell triage
# WHICH device is furthest out of spec -- the first question a commercial LVS
# debugger (ICV VUE / Calibre RVE) answers by sorting mismatches by magnitude.
# D5 adds a top-level "property_mismatches" array, sorted by |delta| DESCENDING,
# plus a "worst_property_mismatch" convenience pointer to element 0.  It reads
# ONLY the property fragments already in the LVS result, so it can never
# disagree with the verdict: no property error => empty ranking, null worst.
#
# GATE (FAIL->PASS + proven-negative, no fabricated ranking):
#   (a) PROPBAD : three widths out of spec by 400% / 50% / 10% => the ranked
#                 list is EXACTLY [worst .. least], its order equals an
#                 independent re-sort of the report's own abs_delta values,
#                 the unit-independent percentages match the known magnitudes,
#                 and worst_property_mismatch == element 0.
#   (b) CLEAN   : an in-spec design => EMPTY ranking + null worst (the feature
#                 cannot invent a mismatch the verdict does not carry).
# It also checks the JSON verdict agrees with the human "Final result:" text.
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
   "$NETGEN_BIN" -batch lvs "sch.spice chain" "$1 chain" setup.tcl "$2.out" -json \
      >"$2.runlog" 2>&1
}

text_match()    { grep -qiE "Final result:.*match uniquely" "$1" && \
                  ! grep -qiE "do NOT match" "$1"; }
text_mismatch() { grep -qiE "Final result:.*(do NOT match|failed)" "$1"; }

# ---- (a) PROPBAD: ranked worst-first, magnitudes real -----------------------
run_lvs lay_propbad.spice propbad
[ -f propbad.json ] || fail "PROPBAD case produced no JSON report"
text_mismatch propbad.out || fail "PROPBAD case: text 'Final result:' is not a mismatch"
"$PYTHON" validate.py propbad.json propbad \
   || fail "PROPBAD case: ranking order/magnitude assertion failed"
# The worst offender (netgen renames Mp2 -> pmos:p2, +150%) must be named in
# the human log too (JSON <-> text parity on the worst offender).
grep -qiE "Worst property mismatch:.*pmos:p2" propbad.out \
   || fail "PROPBAD case: text log did not name the worst offender pmos:p2"
echo "PROPBAD      : ranked [pmos:p2 150% , nmos:n2 50% , nmos:n1 10%], worst=pmos:p2  [JSON==text]"

# ---- (b) PROVEN-NEGATIVE: in-spec design => empty ranking --------------------
run_lvs lay_good.spice good
[ -f good.json ] || fail "CLEAN case produced no JSON report"
text_match good.out || fail "CLEAN case: text 'Final result:' is not a clean match"
"$PYTHON" validate.py good.json clean \
   || fail "CLEAN case: expected empty ranking + null worst"
echo "CLEAN        : property_mismatches [], worst null  [no fabricated ranking]"

echo "PASS: property-mismatch magnitude ranking -- worst offender named first,"
echo "      order == independent |delta| sort, empty on an in-spec design."
exit 0
