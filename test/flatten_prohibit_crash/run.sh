#!/bin/bash
#
# Regression: `flatten prohibit <cell>` must not SEGFAULT -- vibeic fork.
#
# tcltk/tclnetgen.c resolved a cell, then printed a diagnostic naming the
# file's top cell.  GetTopCell() returns NULL whenever no cell in that file
# carries CELL_TOP, which is the ORDINARY outcome when the named cell resolves
# across more than one loaded netlist -- exactly what an LVS setup file does
# when it black-boxes a hardmacro that exists on both the schematic and the
# layout side.  The message dereferenced that NULL unconditionally, so a
# perfectly reasonable setup file killed the whole LVS run with SIGSEGV.  (The
# `tp == NULL` test sitting just above could never fire: tp is dereferenced
# earlier when repstr is taken, so it guarded the wrong pointer.)  The action
# itself -- marking the cell so it is not flattened -- never needed the top
# cell at all.
#
# GATE (crash reproduction + proven-negative, both branches covered):
#   (a) CRASH   `flatten prohibit bb` where bb is in BOTH netlists must exit
#               normally (NOT signal 139/SIGSEGV) and produce a JSON report.
#               This is the FAIL->PASS: before the fix netgen dies here and no
#               report is written at all.
#   (b) EFFECT  the prohibit must actually take effect, not merely survive:
#               netgen reports it will not flatten bb, and the compare then
#               treats bb as a black box instead of flattening it away.
#   (c) BRANCH  the file-qualified form `flatten prohibit "bb 0"` resolves a
#               real top cell, exercising the OTHER side of the new NULL test,
#               and must name that file rather than a number.
#   (d) CONTROL the same compare with NO prohibit still flattens bb and still
#               matches, so the fix changed a diagnostic and nothing else.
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
cp "$HERE"/*.spice "$HERE"/*.tcl "$WORK"/
cd "$WORK" || exit 2

fail() { echo "FAIL: $1"; exit 1; }

verdict() {   # <jsonfile>
   "$PYTHON" -c "import json,sys;print(json.load(open(sys.argv[1]))['verdict'])" "$1"
}

# ---- (a) the crash itself --------------------------------------------------
set +e
"$NETGEN_BIN" -batch lvs "sch.spice dut" "lay.spice dut" setup_prohibit.tcl \
   p.out -json >p.log 2>&1
rc=$?
set -e
# 139 = 128 + SIGSEGV.  Any death by signal is >= 128.
[ "$rc" -lt 128 ] || fail "flatten prohibit CRASHED (exit $rc, signal $((rc-128)))"
[ "$rc" -eq 0 ] || fail "flatten prohibit exited non-zero ($rc)"
[ -f p.json ] || fail "no JSON report produced (run died before writing it)"
echo "CRASH   : \`flatten prohibit bb\` exits 0 and writes a report  [was SIGSEGV]"

# ---- (b) the prohibit actually took effect ---------------------------------
grep -qi "Will not flatten instances of bb" p.log \
   || fail "netgen did not report that it would skip flattening bb"
grep -qi "Flattening instances of bb" p.log \
   && fail "bb was flattened anyway -- prohibit had no effect"
grep -qi "placeholder, treated as a black box" p.out \
   || fail "bb was not treated as a black box after prohibit"
echo "EFFECT  : bb is held as a black box, not flattened  [prohibit is real]"

# ---- (c) the other branch of the NULL test ---------------------------------
"$NETGEN_BIN" -batch lvs "sch.spice dut" "lay.spice dut" \
   setup_prohibit_qualified.tcl q.out -json >q.log 2>&1 \
   || fail "file-qualified prohibit failed"
grep -qi "Will not flatten instances of bb in file sch.spice" q.log \
   || fail "file-qualified prohibit did not name the resolved top cell"
echo "BRANCH  : file-qualified form names the resolved file  [both paths live]"

# ---- (d) control: flatten semantics unchanged ------------------------------
"$NETGEN_BIN" -batch lvs "sch.spice dut" "lay.spice dut" setup_plain.tcl \
   c.out -json >c.log 2>&1 || fail "control compare failed"
[ "$(verdict c.json)" = match ] \
   || fail "control: shuffled-pin black box should still match, got $(verdict c.json)"
echo "CONTROL : without prohibit the compare still matches  [no behaviour drift]"

echo "PASS: \`flatten prohibit\` no longer dereferences a NULL top cell --"
echo "      it survives, takes effect, names the file when it can, and leaves"
echo "      ordinary flatten behaviour untouched."
exit 0
