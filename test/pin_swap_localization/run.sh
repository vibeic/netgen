#!/bin/bash
#
# Regression: near-miss / swapped-pin localization -- vibeic fork A10.
#
# When the interior partition converges but the top-level ports do not line up,
# netgen ends with "Top level cell failed pin matching".  That is true and
# almost useless: it does not say WHICH pins, and the machine report said
# nothing at all, so a consumer of the JSON could not tell this failure from
# any other.  The commonest cause is a swap -- two nets crossed somewhere, so
# both circuits still carry the same port NAMES and only the correspondence is
# wrong.
#
# A10 names them.  The evidence is already in the per-cell `pins` fragment
# (ckt1 ports whose partner slot is the placeholder) plus the cell's own port
# list (`netgen::ports -list`, added for this); the ckt2 ports left over after
# removing those that did match are the counterparts.  When the two sets hold
# the SAME names the ports all exist and only the pairing is wrong -- that is
# reported as a swap.  When the sets differ it is a different fault, and the
# pins are reported plainly rather than mislabeled.
#
# GATE (FAIL->PASS + two proven-negatives, no invented swaps):
#   (a) SWAP    one terminal crossed between nx and ny => verdict mismatch and
#               a `pin_mismatches` entry of kind "swap" naming EXACTLY {P1,P2}
#               on both sides -- P3, which corresponded fine, must NOT appear.
#               The JSON must agree with the text "Pin swap:" line.
#   (b) CLEAN   the repaired layout => verdict match and an EMPTY
#               pin_mismatches array with no "Pin swap"/"Pin mismatch" text.
#               The localizer cannot invent a swap that the verdict does not
#               carry.
#   (c) NOTSWAP a layout whose port SET genuinely differs (P3 renamed PZ) =>
#               still reported, but NOT as a swap: kind must be "unmatched".
#               This is the load-bearing negative -- "swap" is a specific
#               claim, and a classifier that labels every pin failure a swap
#               would pass (a) and (b) but fails here.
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

run_lvs() {   # <layout> <tag>
   "$NETGEN_BIN" -batch lvs "sch.spice dut" "$1 dut" setup.tcl "$2.out" -json \
      >"$2.runlog" 2>&1
}

# ---- (a) the swap is named exactly -----------------------------------------
run_lvs lay_swap.spice swap
[ -f swap.json ] || fail "SWAP produced no JSON report"
"$PYTHON" validate.py swap swap.json || fail "SWAP: JSON assertion failed"
grep -qE "Pin swap:.*\{P2 P1\}|Pin swap:.*\{P1 P2\}" swap.out \
   || fail "SWAP: text log did not name the swapped pins"
echo "SWAP    : kind=swap naming exactly {P1,P2}; P3 excluded  [JSON == text]"

# ---- (b) proven-negative: a clean design invents nothing --------------------
run_lvs lay_good.spice good
"$PYTHON" validate.py good good.json || fail "GOOD: expected an empty report"
grep -qiE "Pin (swap|mismatch):" good.out \
   && fail "GOOD: a clean layout reported a pin fault"
echo "GOOD    : verdict match, pin_mismatches []  [no fabricated swap]"

# ---- (c) proven-negative: a real port-set difference is NOT a swap ----------
run_lvs lay_missing.spice notswap
"$PYTHON" validate.py notswap notswap.json \
   || fail "NOTSWAP: a differing port set was misreported"
grep -qi "Pin swap:" notswap.out \
   && fail "NOTSWAP: a differing port set was labeled a swap"
echo "NOTSWAP : differing port set => kind=unmatched, not swap  [label is real]"

echo "PASS: near-miss pin localization -- the crossed pins are named, a clean"
echo "      design names nothing, and only a genuine same-name mispairing is"
echo "      called a swap."
exit 0
