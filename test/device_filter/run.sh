#!/bin/bash
#
# Regression: declarative device/dummy filtering -- vibeic fork B4.
#
# Dropping filler decaps, dummies and antenna diodes before compare was an
# ad-hoc, per-design hand edit, and the only primitive netgen offered was
# "ignore class <model>", which removes EVERY instance of a model -- including
# the real devices built from that same model, and silently.
#
# B4 adds `filter <model> <property> <op> <value>`: a rule states WHAT it
# removes ("capacitors below 2f"), removes only the instances that satisfy the
# predicate, and RETURNS AND REPORTS THE EXACT COUNT.  A predicate-less spec is
# rejected outright -- "ignore class" already exists for callers who genuinely
# mean the blanket case.
#
# This feature RELAXES what LVS compares, so the negatives are the deliverable,
# not the positive.  The fixtures are built so the filter is one step away from
# swallowing something real:
#   Cfill1/2  1f   fillers -- the only devices meant to be dropped
#   Csmall    3f   a REAL device that RESEMBLES a dummy: same model, just above
#                  the 2f threshold.  A filter even slightly too wide eats it.
#   Creal    10f   an unambiguously real device
# The schematic has 2 fillers, the layout 5 -- a difference that is legitimate
# and is the whole reason to filter.
#
# GATE (FAIL->PASS + four proven-negatives):
#   (1) PLAIN     fillers-only difference, no filter => MISMATCH, and
#                 filtered_devices.total == 0.  Establishes the flip is real.
#   (2) FILTERED  same compare + `filter c value lt 2f` => MATCH, with EXACTLY
#                 7 instances removed (2 schematic + 5 layout) and the rule
#                 echoed field-for-field.  An off-by-one predicate changes the
#                 count and fails.
#   (3) NEG-real  the real 10f capacitor MISSING, filter active => still
#                 MISMATCH.  A filter must not turn a missing device into a
#                 pass.
#   (4) NEG-small the 3f capacitor MISSING, filter active => still MISMATCH.
#                 This is the sharp one: it is the same model as a filler and
#                 sits just outside the predicate, so a filter a hair too wide
#                 would hide it.
#   (5) OVERBROAD `filter c` with no predicate => REJECTED with a diagnostic,
#                 nothing removed, and the fillers-only compare still MISMATCHes
#                 -- the blanket spec cannot relax anything.
#   In (3) and (4) the report must STILL disclose the filtered count: a
#   relaxation that is invisible in the machine report is the failure mode this
#   feature exists to avoid.  Verdicts are read from the structured `verdict`
#   field, never from a text phrase.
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
cp "$HERE"/*.spice "$HERE"/*.tcl "$HERE"/validate.py "$WORK"/
cd "$WORK" || exit 2

fail() { echo "FAIL: $1"; exit 1; }

run_lvs() {   # <layout> <setup> <tag>
   "$NETGEN_BIN" -batch lvs "sch.spice dut" "$1 dut" "$2" "$3.rpt" -json \
      >"$3.log" 2>&1
   [ -f "$3.json" ] || fail "$3: no JSON report produced"
}

# ---- (1) baseline: the fillers really do break the compare ------------------
run_lvs lay_fillers.spice setup_plain.tcl plain
"$PYTHON" validate.py plain plain.json || fail "PLAIN assertion failed"
echo "PLAIN     : fillers-only diff => MISMATCH, nothing filtered"

# ---- (2) the filter drops exactly the fillers -------------------------------
run_lvs lay_fillers.spice setup_filter.tcl filt
"$PYTHON" validate.py filtered filt.json || fail "FILTERED assertion failed"
grep -q "Device filter: 7 instance(s) of model 'c' removed where value lt 2e-15" \
   filt.rpt || fail "FILTERED: text log does not state what the filter removed"
echo "FILTERED  : => MATCH, exactly 7 fillers removed  [JSON == text]"

# ---- (3) proven-negative: a missing REAL device still fails -----------------
run_lvs lay_missing_real.spice setup_filter.tcl negreal
"$PYTHON" validate.py neg_real negreal.json || fail "NEG-real assertion failed"
echo "NEG-real  : missing 10f device => still MISMATCH, filtering disclosed"

# ---- (4) proven-negative: a near-threshold real device still fails ----------
run_lvs lay_missing_small.spice setup_filter.tcl negsmall
"$PYTHON" validate.py neg_small negsmall.json || fail "NEG-small assertion failed"
echo "NEG-small : missing 3f device just outside the predicate => still"
echo "            MISMATCH  [a slightly wider filter would have hidden it]"

# ---- (5) proven-negative: a predicate-less spec is refused ------------------
run_lvs lay_fillers.spice setup_overbroad.tcl over
grep -qi "filter must state a property predicate" over.log \
   || fail "OVERBROAD: predicate-less spec was not rejected with a diagnostic"
"$PYTHON" validate.py overbroad over.json || fail "OVERBROAD assertion failed"
echo "OVERBROAD : predicate-less spec rejected, nothing filtered, still MISMATCH"

echo "PASS: declarative device filtering -- the rule drops exactly the devices"
echo "      it names, always says how many, cannot rescue a missing real"
echo "      device, and refuses to act as a blanket model filter."
exit 0
