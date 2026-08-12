#!/bin/bash
#
# Regression: connectivity-based global (power/ground) correspondence.
#
# The vibeic LVS-fidelity fix in base/{flatten.c,netcmp.c,objlist.h}:
#   netgen matched top-level global-derived pins (power/ground promoted from
#   `.global` nets) ONLY by NAME. When extraction renames a power net (VDD ->
#   VPWR, VSS -> VGND) the connectivity partition still matched the nets
#   ("Netlists match uniquely"), but the final MatchPins step reported the
#   globals as "**Mismatch**" purely because the names differ, so LVS failed
#   with "Top level cell failed pin matching".
#
#   The fix marks a port promoted from a global with a PORT_GLOBAL flag and,
#   in MatchPins, accepts two global-derived pins whose NODES are already
#   corresponded by the connectivity partition (the position-matched entries
#   of the same NodeClass) even when their NAMES differ. It can never leak a
#   false match: a global whose device-terminal fanout is NOT isomorphic lands
#   in a different NodeClass, so the two pins are never corresponded and the
#   name-mismatch path still fires.
#
# PASS criteria (patched netgen):
#   (1) GOOD (flat)  : renamed globals, isomorphic topology  => MATCH.
#   (2) PROVEN-NEG   : renamed globals, SAME device/net count but a
#                      NON-isomorphic power fanout            => MISMATCH.
#   (3) GOOD (hier)  : renamed globals promoted through a subcell hierarchy
#                      => MATCH (exercises the global->port promotion path).
#   Stock (unpatched) netgen FAILs (1) and (3) ("failed pin matching").
#
# chip/PDK-AGNOSTIC; generic power/ground net names only (NDA-clean).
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
matched() { grep -qiE "Circuits match uniquely|Netlists match uniquely" "$1"; }

run_lvs() {   # <sch> <lay> <rpt>
   "$NETGEN_BIN" -batch lvs "$1 top" "$2 top" setup.tcl "$3" >"$3.log" 2>&1
}

# ---- 1. GOOD flat: renamed globals, isomorphic => MATCH --------------------
run_lvs sch_flat.spice lay_flat_good.spice good_flat.rpt
matched good_flat.rpt || fail "GOOD flat (renamed isomorphic globals) did not MATCH"
grep -qi "matched by connectivity" good_flat.rpt \
   || fail "GOOD flat matched but not via the connectivity-global path"
echo "GOOD flat  : MATCH (VDD=VPWR / VSS=VGND matched by connectivity)"

# ---- 2. PROVEN-NEGATIVE: non-isomorphic power fanout => MISMATCH -----------
run_lvs sch_flat.spice lay_flat_bad.spice bad_flat.rpt
if matched bad_flat.rpt; then
   fail "BAD flat (non-isomorphic renamed global) MATCHed -- false-match leak!"
fi
echo "BAD  flat  : MISMATCH (non-isomorphic global not rescued -- no leak)"

# ---- 3. GOOD hierarchical: renamed globals through a subcell => MATCH ------
run_lvs sch_hier.spice lay_hier_good.spice good_hier.rpt
matched good_hier.rpt || fail "GOOD hier (renamed globals through hierarchy) did not MATCH"
echo "GOOD hier  : MATCH (global->port promotion + connectivity match)"

echo "PASS: connectivity-based global correspondence matches renamed isomorphic"
echo "      globals; a non-isomorphic renamed global still MISMATCHes."
exit 0
