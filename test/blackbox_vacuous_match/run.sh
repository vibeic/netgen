#!/bin/bash
#
# Regression (vibeic fork, J1): a no-flatten black box must not be declared a
# clean MATCH on ZERO corresponded pins -- a vacuous LVS false-clean.
#
# THE DEFECT
#   When a cell is held as a black box (`flatten prohibit`, or an
#   instanced-but-undefined placeholder) and the two sides' port COUNTS agree,
#   MatchPins (base/netcmp.c) paired the still-uncovered ports by POSITION with
#   no name check.  For a black box whose ports carry genuinely different real
#   names (A B C vs X Y Z) that already failed name- and connectivity-matching,
#   this silently covered every pin, so MatchPins returned "equivalent", netgen
#   printed an EMPTY pin table + "Cell pin lists are equivalent." and the run
#   reported "Circuits match uniquely" -- a MATCH with ZERO pins actually
#   corresponded.  An LVS false-clean is the defect class that reaches silicon.
#
# THE FIX
#   Trust POSITION only when it is the sole correspondence signal available --
#   i.e. at least one side's pin i is a SYNTHETIC placeholder name (an
#   instanced-only stub names its ports "1".."N" by ordinal; see spice.c).
#   When BOTH sides carry real declared names that failed to correspond,
#   positional pairing is not positive evidence; refuse it and flag the pin
#   mismatch.  A black box then matches only on POSITIVE evidence (names or
#   connectivity actually corresponded), never on the mere absence of a
#   detected mismatch.
#
# GATE (the machine JSON `verdict` is authoritative over the text):
#   POS   : bb DEFINED on one side, only INSTANCED (synthetic pins) on the
#           other -> MATCH.  This is the legit case the positional fallback
#           exists for; it exercises the fix and FAILS if the fix over-tightens
#           (a black box the engine cannot trivially match by name).
#   NEG-a : bb A B C vs X Y Z, prohibit flatten -> MISMATCH (zero corresponded).
#           Stock/pre-fix netgen returns MATCH here -- the leak.
#   NEG-b : bb A B C vs A B Z, prohibit flatten -> MISMATCH (A,B correspond, C
#           vs Z does not; a partially-corresponded black box is not waved
#           through), and the report names C / Z as "(no matching pin)".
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
cp "$HERE"/*.spice "$HERE"/*.tcl "$WORK"/
cd "$WORK" || exit 2

fail() { echo "FAIL: $1"; exit 1; }

verdict() {   # <jsonfile>  -> the authoritative machine verdict
   "$PYTHON" -c "import json,sys;print(json.load(open(sys.argv[1]))['verdict'])" "$1"
}

run_lvs() {   # <sch> <lay> <setup> <out>
   "$NETGEN_BIN" -batch lvs "$1 dut" "$2 dut" "$3" "$4" -json >"$4.log" 2>&1
}

# ---- POS: legit black box (defined vs instanced-only stub) => MATCH ---------
run_lvs def.spice stub.spice setup_empty.tcl pos.out
grep -qi "black box\|placeholder" pos.out \
   || fail "POS: bb was not actually treated as a black box (test would be vacuous)"
[ "$(verdict pos.json)" = match ] \
   || fail "POS: legit defined-vs-stub black box should MATCH, got $(verdict pos.json)"
echo "POS   : defined-vs-stub black box MATCHes (positional fallback, synthetic pins)"

# ---- NEG-a: real different names, zero corresponded => MISMATCH -------------
run_lvs sch.spice lay_diffnames.spice setup_prohibit.tcl nega.out
[ "$(verdict nega.json)" = mismatch ] \
   || fail "NEG-a: black box with ZERO corresponded pins must NOT match, got $(verdict nega.json) -- VACUOUS FALSE-CLEAN LEAK"
echo "NEG-a : bb A B C vs X Y Z -> MISMATCH (no vacuous clean match)"

# ---- NEG-b: partial correspondence => MISMATCH, and the report names it -----
run_lvs sch.spice lay_partial.spice setup_prohibit.tcl negb.out
[ "$(verdict negb.json)" = mismatch ] \
   || fail "NEG-b: partially-corresponded black box must NOT be waved through, got $(verdict negb.json)"
grep -qi "no matching pin" negb.out \
   || fail "NEG-b: mismatched black-box pin (C / Z) was not reported as uncorresponded"
echo "NEG-b : bb A B C vs A B Z -> MISMATCH (C/Z uncorresponded, not waved through)"

echo "PASS: a black box matches only on POSITIVE pin correspondence; a black box"
echo "      with zero (or partial) corresponded pins no longer yields a vacuous"
echo "      clean MATCH, while a legitimate defined-vs-stub black box still matches."
exit 0
