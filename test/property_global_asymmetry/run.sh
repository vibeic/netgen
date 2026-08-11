#!/bin/bash
#
# Regression: a global-derived port must not be read as a "no-connect".
#
# THE DEFECT (measured 2026-08-12 on ghcr.io/vibeic/vibeic-eda:0.2.86).
# `objlist->flags` is a bitfield, and upstream's PropertyMatch() treats it as
# holding exactly one bit: it compares node1->flags against node2->flags by
# WHOLE VALUE, its own comment says "a no-connect node ... has non-zero flags",
# and its diagnostic prints any non-zero value as "no connects".
#
# Our fork added a second bit to that same word -- PORT_GLOBAL (objlist.h),
# set in ConvertGlobals() (flatten.c) on every port promoted from a global net.
# Whole-value comparison then reads "promoted global" as "no-connect", and the
# two sides differ whenever only ONE netlist declares the rails global.
#
# That is not a corner case. It is the ordinary schematic-vs-layout pairing: a
# SPICE netlist from xschem / Xyce / hand-written source carries `.global VDD
# VSS`, while the extracted netlist from magic `ext2spice` carries the rails as
# explicit ports. On the shipped binary, this directory's two netlists -- which
# are device-for-device identical -- produced:
#
#   Netlists match uniquely with property errors.
#     Parallelized instances disagree on pin connections.
#       Circuit1 instance pfet:1 pin VDD connections are no connects (2)
#       Circuit2 instance pfet:1 pin VDD connections are tied together (0)
#   Final result: Circuits do NOT match uniquely (property errors present)
#
# The "(2)" is PORT_GLOBAL printed as a no-connect count. Note the first line:
# the TOPOLOGY matched perfectly. Only the bogus property errors demoted the
# verdict -- and every downstream consumer follows the verdict, so a clean LVS
# became a failure on the most common real-world input.
#
# Pristine upstream (e1528a7), built from source and run on the same pair in
# the same container, reports "Circuits match uniquely" with zero property
# errors. The regression was ours, and the fix restores upstream's answer.
#
# THE FIX. base/netcmp.c PropertyMatch() now asks for the bit it MEANS --
# NODE_NOCONNECT(n) == ((n)->flags & NO_CONNECT) -- at every read, named once
# and #undef'd after the loop so a later reader cannot reintroduce the
# collision by copying a neighbour. PORT_GLOBAL's legitimate use in MatchPins
# (netcmp.c, which already reads it with `&`) is untouched, and
# test/connectivity_global_match still passes.
#
# WHY THIS TEST EXISTS SEPARATELY. All 13 pre-existing fork suites pass on the
# BROKEN binary -- measured. None of them pairs a `.global` netlist against a
# ported one through the parallel-merge path, so nothing in the fork could see
# this. That is the gap this closes.
#
# PASS criteria (patched netgen):
#   1. the two netlists MATCH uniquely;
#   2. zero "Parallelized instances disagree" lines;
#   3. no pin is described as "no connects" -- there are no no-connects here,
#      every terminal is tied to a rail or a signal.
#   Stock (unpatched-for-this) netgen fails 1, 2 and 3.
#
# chip/PDK-agnostic; generic SPICE MOSFET model names only (NDA-clean).
#
# Usage:  ./run.sh [NETGEN_BIN]     (must be the PATCHED netgen)
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
NETGEN_BIN="${1:-${NETGEN:-netgen}}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$HERE"/*.spice "$HERE"/setup.tcl "$WORK"/
cd "$WORK" || exit 2

fail() { echo "FAIL: $1"; exit 1; }

"$NETGEN_BIN" -batch lvs "sch.spice inv" "lay.spice inv" setup.tcl out.rpt \
    > run.log 2>&1

# The run must have actually happened -- an aborted netgen produces no report
# and would otherwise satisfy every "absence of a bad string" check below.
[ -s out.rpt ] || fail "no report was produced (netgen did not complete)"
grep -q "LVS Done." run.log || fail "netgen did not reach 'LVS Done.'"

verdict="$(grep -E '^Final result' out.rpt | head -1)"
[ -n "$verdict" ] || fail "report carries no 'Final result:' line"

# 1. the verdict itself
case "$verdict" in
   *"match uniquely"*)
      case "$verdict" in
         *"do NOT match"*)
            fail "identical netlists MISMATCHed: $verdict" ;;
      esac ;;
   *) fail "unexpected verdict: $verdict" ;;
esac

# 2. no bogus property errors
n_dis="$(grep -c 'Parallelized instances disagree' out.rpt || true)"
[ "$n_dis" = "0" ] || fail "$n_dis 'Parallelized instances disagree' line(s) on \
device-for-device identical netlists -- a global-derived port is being read as \
a no-connect"

# 3. and specifically, nothing here is a no-connect
if grep -q 'connections are no connects' out.rpt; then
   echo "--- offending lines ---"
   grep -n 'connections are no connects' out.rpt | head -5
   fail "a pin tied to a rail was reported as 'no connects' (PORT_GLOBAL read \
through the NO_CONNECT bit)"
fi

echo "MATCH      : .global netlist vs ported netlist match uniquely"
echo "PROPERTY   : 0 parallelized-instance disagreements"
echo "NO-CONNECT : no rail-tied pin reported as a no-connect"
echo "PASS: a port promoted from a global net is no longer read as a no-connect."
exit 0
