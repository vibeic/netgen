#!/bin/bash
#
# Regression: power/ground globals derived from Liberty pg_pin groups -- C4.
#
# Reconciling a schematic that declares ".global VDD VSS" with an extracted
# netlist that carries VPWR/VGND as ordinary nets needs those names promoted to
# global scope.  Today the caller hand-lists them (-nopower="VPWR VGND"), which
# is a per-PDK list that silently rots the moment a standard-cell library is
# swapped.  A standard-cell library already DECLARES its own power pins, so C4
# adds -pgpin=<liberty> and takes the names from there.
#
# Only the pg_pin GROUP NAMES are read.  They are fed into exactly the same
# global-scope machinery -nopower uses, so declaring a global can never make a
# real mismatch pass -- which is what the negatives below pin down.
#
# GATE (FAIL->PASS + three proven-negatives):
#   (a) BASE    no option        => MISMATCH (the globals really are required,
#               so the positive case below is a genuine flip, not a no-op).
#   (b) PGPIN   -pgpin=demo.lib  => MATCH, and netgen must report harvesting
#               EXACTLY {VPWR VGND}.  demo.lib is salted with decoys a sloppy
#               parser falls for: a pg_pin named inside a /* comment */, an
#               attribute value DECOYNET inside the pg_pin group, ordinary
#               pin(A)/pin(Y) groups whose names are a suffix-match for
#               "pg_pin(", and a duplicate pg_pin pair in a second cell that
#               must de-duplicate.  Harvesting anything other than exactly
#               VPWR and VGND fails the gate.
#   (c) WRONG   -pgpin=wrong.lib => still MISMATCH.  Its pg_pins (VBB/VNN) do
#               not occur in the design, so nothing is reconciled.  Proves the
#               option is not a blanket "make it pass".
#   (d) REALBUG -pgpin=demo.lib against a layout whose power fanout is genuinely
#               NON-isomorphic (Mp1/Mn1 swapped onto the wrong rails) => still
#               MISMATCH.  Proves correct globals do not mask a real error.
#   (e) EMPTY   -pgpin=<a netlist, not a library> => harvests nothing and the
#               verdict is unchanged from BASE.  Proves the harvest reports
#               honestly instead of inventing names.
#
# chip/PDK-AGNOSTIC: the .lib fixtures are hand-written for this test with
# generic cell/net names and no characterization data (NDA-clean).
#
# Usage:  ./run.sh [NETGEN_BIN]     (must be the PATCHED netgen)
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
NETGEN_BIN="${1:-${NETGEN:-netgen}}"
PYTHON="${PYTHON:-python3}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$HERE"/*.spice "$HERE"/*.lib "$HERE"/setup.tcl "$WORK"/
cd "$WORK" || exit 2

fail() { echo "FAIL: $1"; exit 1; }

verdict() { "$PYTHON" -c "import json,sys;print(json.load(open(sys.argv[1]))['verdict'])" "$1"; }

run_lvs() {   # <layout> <tag> [extra args...]
   "$NETGEN_BIN" -batch lvs "sch_flat.spice top" "$1 top" setup.tcl "$2.rpt" \
      -json "${@:3}" >"$2.log" 2>&1
}

# ---- (a) baseline: the globals really are required --------------------------
run_lvs lay_noglobal.spice base
[ "$(verdict base.json)" = mismatch ] \
   || fail "BASE should MISMATCH without globals, got $(verdict base.json)"
echo "BASE    : MISMATCH without any global option  [the flip below is real]"

# ---- (b) the harvest: correct names, exact set ------------------------------
run_lvs lay_noglobal.spice pg -pgpin=demo.lib
harvest=$(sed -n 's/^Liberty pg_pin globals from demo.lib: //p' pg.log | tr -s ' ')
[ -n "$harvest" ] || fail "PGPIN: netgen reported no pg_pin harvest at all"
[ "$harvest" = "VPWR VGND" ] \
   || fail "PGPIN: harvested [$harvest], expected exactly [VPWR VGND] (decoy leaked)"
[ "$(verdict pg.json)" = match ] \
   || fail "PGPIN: should MATCH with Liberty-derived globals, got $(verdict pg.json)"
echo "PGPIN   : harvested exactly {VPWR VGND} -> MATCH  [decoys rejected]"

# ---- (c) proven-negative: wrong PG names change nothing ---------------------
run_lvs lay_noglobal.spice wrong -pgpin=wrong.lib
wharvest=$(sed -n 's/^Liberty pg_pin globals from wrong.lib: //p' wrong.log | tr -s ' ')
[ "$wharvest" = "VBB VNN" ] \
   || fail "WRONG: harvested [$wharvest], expected exactly [VBB VNN]"
[ "$(verdict wrong.json)" = mismatch ] \
   || fail "WRONG: unrelated PG names made the compare PASS -- leak!"
echo "WRONG   : PG names absent from the design -> still MISMATCH  [no blanket pass]"

# ---- (d) proven-negative: correct globals must not mask a real fault --------
run_lvs lay_bad_noglobal.spice realbug -pgpin=demo.lib
[ "$(verdict realbug.json)" = mismatch ] \
   || fail "REALBUG: a non-isomorphic power fanout PASSed under -pgpin -- leak!"
echo "REALBUG : correct globals + swapped rails -> still MISMATCH  [no masking]"

# ---- (e) proven-negative: nothing to harvest is reported honestly -----------
run_lvs lay_noglobal.spice empty -pgpin=sch_flat.spice
grep -q "Liberty pg_pin globals from sch_flat.spice: (none found)" empty.log \
   || fail "EMPTY: harvesting a non-Liberty file did not report '(none found)'"
[ "$(verdict empty.json)" = mismatch ] \
   || fail "EMPTY: a file with no pg_pin groups still changed the verdict"
echo "EMPTY   : no pg_pin groups -> '(none found)', verdict unchanged  [honest]"

echo "PASS: Liberty pg_pin harvest -- exactly the declared PG pins become"
echo "      globals, decoys are rejected, and neither wrong names nor correct"
echo "      names can turn a genuine mismatch into a pass."
exit 0
