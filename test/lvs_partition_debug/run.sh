#!/bin/bash
#
# Regression: partition-refinement debug trace (NETCMP_DEBUG=1) -- vibeic
# fork E4.
#
# Stock netgen reports THAT a compare failed and prints the surviving illegal
# class, but never how the refinement got there.  "Why did these two nets
# never separate" is today answered by reading base/netcmp.c, which is the
# observability gap ICV VUE / Pegasus DRE close with an interactive debug
# mode.  E4 makes Iterate() narrate each refinement pass under NETCMP_DEBUG=1
# and, at the fixpoint, name the nets left in every unresolved class together
# with the fanout degree that failed to separate them.
#
# A debug dump is trivially fakeable, so the gate never trusts the trace on
# its own -- it ties the trace to state the trace does not own:
#
#   (a) MIXED : a layout that shorts one structure and opens another =>
#               the C trace's unresolved class must name EXACTLY the nets the
#               Tcl-side JSON report independently localizes as shorts/opens,
#               and each net's traced fanout DEGREE must equal that net's
#               terminal count in the report, and those degrees must sum
#               across each fault (na1+nb1 == nab1, na2+nb2 == nab2).  The
#               trace is produced in netcmp.c and the report is built from the
#               badnets structure in Tcl, so agreement is only possible if the
#               trace really is reading the partition the verdict came from.
#   (b) GOOD  : proven-negative on the ANALYSIS -- an in-spec layout converges
#               with ZERO unresolved classes and dumps no class at all.
#   (c) OFF   : proven-negative on the INSTRUMENTATION -- with NETCMP_DEBUG
#               unset, not one debug line appears on stderr, in the LVS
#               logfile, or in the JSON report, so normal runs are untouched.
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

# ---- (a) MIXED: trace must agree with the independent JSON localization ----
NETCMP_DEBUG=1 "$NETGEN_BIN" -batch lvs "sch.spice dut" "lay_mixed.spice dut" \
   setup.tcl mixed.out -json >mixed.runlog 2>mixed.dbg
[ -f mixed.json ] || fail "MIXED produced no JSON report"
grep -q "NETCMP_DEBUG" mixed.dbg || fail "MIXED: NETCMP_DEBUG=1 emitted no trace"
"$PYTHON" validate.py mixed mixed.dbg mixed.json \
   || fail "MIXED: trace/report cross-check failed"
echo "MIXED : refinement narrated; unresolved class == JSON-localized nets,"
echo "        fanout degrees match the report and sum across each fault"

# ---- (b) GOOD: proven-negative on the analysis -----------------------------
NETCMP_DEBUG=1 "$NETGEN_BIN" -batch lvs "sch.spice dut" "lay_good.spice dut" \
   setup.tcl good.out -json >good.runlog 2>good.dbg
grep -q "NETCMP_DEBUG" good.dbg || fail "GOOD: NETCMP_DEBUG=1 emitted no trace"
"$PYTHON" validate.py good good.dbg || fail "GOOD: expected a clean convergence"
echo "GOOD  : converged with 0 unresolved classes, no class dump"

# ---- (c) OFF: proven-negative on the instrumentation -----------------------
"$NETGEN_BIN" -batch lvs "sch.spice dut" "lay_mixed.spice dut" \
   setup.tcl off.out -json >off.runlog 2>off.dbg
"$PYTHON" validate.py off off.dbg || fail "OFF: trace leaked without NETCMP_DEBUG"
grep -q "NETCMP_DEBUG" off.out && fail "OFF: debug text leaked into the LVS logfile"
grep -q "NETCMP_DEBUG" off.json && fail "OFF: debug text leaked into the JSON report"
grep -q "NETCMP_DEBUG" off.runlog && fail "OFF: debug text leaked onto stdout"
echo "OFF   : NETCMP_DEBUG unset => no trace on stderr, in the logfile,"
echo "        on stdout, or in the JSON  [opt-in, zero pollution]"

echo "PASS: partition-refinement debug trace -- the C-side narration agrees"
echo "      net-for-net and degree-for-degree with the Tcl-side verdict, a"
echo "      clean design resolves everything, and it is silent when unset."
exit 0
