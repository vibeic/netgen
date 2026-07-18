#!/bin/bash
#
# Regression: netlist-level OPEN localization -- balanced-class decomposition
# + stranded-terminal fragments -- G2.
#
# G1 localized a short or an open from the net-COUNT imbalance of an illegal
# LVS class.  That test is structurally blind to the case this gate builds: a
# single layout that SHORTS one structure (na1,nb1 -> nab1) and OPENS another
# (nab2 -> na2,nb2) at the same time.  The merge removes a net and the split
# adds one back, so the class comes out BALANCED (3 nets vs 3) and the count
# rule localizes NOTHING -- stock + G1 report shorts [] and opens [] here.
#
# G2 decomposes such a class by the invariant that actually holds: device
# fanout is CONSERVED across a merge or a break.  It finds the minimal
# sub-groups whose per-terminal fanout vectors agree on both sides, reads the
# direction off the group sizes, and reports the PER-FRAGMENT fanout -- the
# terminals stranded on each side of the break.
#
# GATE (FAIL->PASS + proven-negative + direction-aware + conservation):
#   GOOD  : in-spec layout                  => verdict match, shorts [], opens [].
#   MIXED : A shorted + B opened together   => verdict mismatch, EXACTLY one
#           short {na1,nb1}->{nab1} AND EXACTLY one open {nab2}->{na2,nb2},
#           neither mislabeled (short shrinks the net count, open grows it),
#           each carrying per-fragment stranded terminals that SUM EXACTLY to
#           the collapsed net's fanout.  That conservation law is what makes
#           the gate unfakeable: a constant label, a duplicated dump of the
#           whole net, or an invented fragment all break the sum.  JSON
#           `shorts`/`opens` agree with the text-log "Netlist short/open"
#           lines, and the report is valid JSON.
#   GOOD is the repaired MIXED layout, so the localizer flips clean<->flagged.
#
# chip/PDK-agnostic; generic device model names only (NDA-clean).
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

run_lvs() {   # <ckt1spec> <ckt2spec> <tag>
   "$NETGEN_BIN" -batch lvs "$1" "$2" setup.tcl "$3.out" -json \
      >"$3.runlog" 2>&1
}

# The text log must name the same nets as the JSON (machine==text link).
text_names_short() { grep -qE "Netlist short:.*\{na1 nb1\}.*\{nab1\}" "$1"; }
text_names_open()  { grep -qE "Netlist open:.*\{nab2\}.*\{na2 nb2\}"  "$1"; }
text_no_fault()    { ! grep -qiE "Netlist (short|open):" "$1"; }

# ---- GOOD (proven-negative) ------------------------------------------------
run_lvs "sch.spice dut" "lay_good.spice dut" good
[ -f good.json ] || fail "GOOD produced no JSON report"
text_no_fault good.out || fail "GOOD: text log reports a short/open on a clean layout"
"$PYTHON" validate.py good.json good || fail "GOOD: JSON assertion failed"
echo "GOOD  : verdict match, shorts [], opens []  [no fabricated localize]"

# ---- MIXED (short + open coexist, direction-aware) -------------------------
run_lvs "sch.spice dut" "lay_mixed.spice dut" mixed
[ -f mixed.json ] || fail "MIXED produced no JSON report"
text_names_short mixed.out || fail "MIXED: text log does not name short {na1 nb1}->{nab1}"
text_names_open  mixed.out || fail "MIXED: text log does not name open {nab2}->{na2 nb2}"
"$PYTHON" validate.py mixed.json mixed || fail "MIXED: JSON assertion failed"
echo "MIXED : short {na1,nb1}->{nab1} AND open {nab2}->{na2,nb2}  [JSON == text]"

echo "PASS: open localization + short/open coexistence -- both faults localized"
echo "      in one report, direction-aware, and a clean layout localizes nothing."
exit 0
