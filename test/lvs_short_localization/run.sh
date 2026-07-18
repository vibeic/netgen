#!/bin/bash
#
# Regression: netlist-level short / open localization -- vibeic fork G1.
#
# When two schematic nets are merged into one in layout (a short), or one is
# split into two (an open), stock netgen only reported "Top level cell failed
# pin matching" plus an unmatched-net count -- you could not tell WHICH nets.
# G1 reads the corresponded net fragments netgen already exposes (`badnets`):
# an illegal net class whose two sides carry a different number of distinct
# nets IS the short/open, and the specific nets + bridging device fanout are
# right there.  It surfaces them as machine `shorts`/`opens` arrays in the
# JSON report and as text lines in the log.
#
# GATE (FAIL->PASS + proven-negative + direction-aware, no false localize):
#   GOOD  : na, nb kept distinct        => verdict match,   shorts [], opens [].
#   SHORT : na, nb merged into nab      => verdict mismatch, ONE short naming
#                                          {na,nb}->{nab} with a bridge fanout;
#                                          opens []  (not mislabeled).
#   OPEN  : same pair, circuits swapped => verdict mismatch, ONE open naming
#                                          {nab}->{na,nb}; shorts []  -- proves
#                                          the classifier is genuinely
#                                          direction-aware, not hardcoded.
#   The JSON `shorts`/`opens` must AGREE with the text-log "Netlist short/open"
#   line (both name the same nets), and the report must be valid JSON.
#   GOOD is the repaired SHORT, so the localizer flips clean<->flagged.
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

# text-log helpers: the "Netlist short/open" line must name the same nets as
# the JSON (this is the machine-agrees-with-text link that kills false-PASS).
text_names_short() { grep -qE "Netlist short:.*\{na nb\}.*\{nab\}" "$1"; }
text_names_open()  { grep -qE "Netlist open:.*\{nab\}.*\{na nb\}"  "$1"; }
text_no_fault()    { ! grep -qiE "Netlist (short|open):" "$1"; }

# ---- GOOD ------------------------------------------------------------------
run_lvs "sch.spice dut" "lay_good.spice dut" good
[ -f good.json ] || fail "GOOD produced no JSON report"
text_no_fault good.out || fail "GOOD: text log reports a short/open on a clean layout"
"$PYTHON" validate.py good.json good || fail "GOOD: JSON assertion failed"

# ---- SHORT -----------------------------------------------------------------
run_lvs "sch.spice dut" "lay_short.spice dut" short
[ -f short.json ] || fail "SHORT produced no JSON report"
text_names_short short.out || fail "SHORT: text log does not name {na nb}->{nab}"
"$PYTHON" validate.py short.json short || fail "SHORT: JSON assertion failed"

# ---- OPEN (circuits swapped) ----------------------------------------------
run_lvs "lay_short.spice dut" "sch.spice dut" open
[ -f open.json ] || fail "OPEN produced no JSON report"
text_names_open open.out || fail "OPEN: text log does not name {nab}->{na nb}"
"$PYTHON" validate.py open.json open || fail "OPEN: JSON assertion failed"

echo "PASS: netlist-level short/open localization -- the specific merged/split"
echo "      nets and bridging device are named in both the JSON and the text"
echo "      log; clean layouts localize nothing; direction-aware (short<->open)."
