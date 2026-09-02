#!/bin/bash
#
# Regression: a modeled two-port device that also names a BODY/BULK terminal.
#
# SPICE spells a semiconductor resistor or capacitor that ties to a well or
# substrate as
#
#     R1 plus minus sub  resmod  w=0.5u l=76.8u
#     C1 top  bottom sub  capmod  w=10u  l=10u
#
# The netgen SPICE reader read only two nodes and then took the NEXT bare
# token as the model name -- so `sub` became the model, the real model name
# was dropped without a word, and the body terminal was never wired at all.
# Three consequences, all silent:
#
#   * every per-device rule a PDK setup deck declares -- `permute`, `series`,
#     `parallel`, `tolerance`, `delete` -- is keyed on the DEVICE NAME, so
#     none of them bound to anything.  A deck saying
#         property "-circuit1 resmod" tolerance {l 0.01} {w 0.01}
#     had no effect whatsoever, and a 0.00638% length delta was reported as a
#     property error at cutoff=0%, turning an LVS-clean design red.
#   * a resistor and a capacitor that share a bulk net were compared as
#     instances of the SAME device class (both "models" were named `sub`).
#   * the bulk net vanished:  the cell lost a net and gained a "disconnected
#     node" report for a node that is in fact connected.
#
# GATE (FAIL->PASS + four proven-negatives):
#   (1) IN-TOL    3-terminal devices, l 0.00638% apart, deck tolerance 1%
#                 => MATCH, devices named `resmod`/`capmod`, 3 nets, and no
#                 disconnected-node report for the bulk net.
#   (2) OUT-TOL   same pair with l 15.8% apart => still MISMATCH, and the
#                 report says cutoff=1%.  The fix is a TOLERANCE, not a
#                 blanket pass:  a cutoff of 0% here would mean the deck is
#                 still inert, and no error at all would mean the compare
#                 stopped checking.
#   (3) BODY-OK   identical geometry, bulk correctly tied => MATCH.  The
#                 positive control for (4).
#   (4) BODY-BAD  the SAME pair with only the resistor's bulk terminal moved
#                 (shorted to its own end_b) => MISMATCH.  The third terminal
#                 must be COMPARED, not quietly dropped:  a "fix" that merely
#                 skipped the extra node would pass (3) and fail here.
#   (5) TWO-TERM  the ordinary two-terminal modeled resistor still matches
#                 inside tolerance and still fails outside it, so the common
#                 shape is proven unchanged.
#
# chip/PDK-AGNOSTIC; generic model names only (NDA-clean).
#
# Usage:  ./run.sh [NETGEN_BIN]     (must be the PATCHED netgen)
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
NETGEN_BIN="${1:-${NETGEN:-netgen}}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$HERE"/*.cir "$HERE"/*.sp "$HERE"/*.tcl "$WORK"/
cd "$WORK" || exit 2

fail() { echo "FAIL: $1"; [ -n "${2:-}" ] && sed 's/^/     | /' "$2"; exit 1; }

run_lvs() {   # <layout> <schematic> <tag>
   "$NETGEN_BIN" -batch lvs "$1 dut" "$2 dut" setup.tcl "$3.rpt" >"$3.log" 2>&1
   [ -f "$3.rpt" ] || fail "$3: netgen produced no report" "$3.log"
}

matched()    { grep -q '^Final result: Circuits match uniquely\.' "$1.rpt"; }

# ---- (1) the device is named, the bulk is wired, the tolerance binds -------
run_lvs lay.cir sch_intol.sp intol
matched intol || fail "IN-TOL: a 0.00638% delta inside a declared 1% tolerance
      did not match -- the deck's per-device rules are still inert" intol.rpt
grep -q 'resmod (1)' intol.rpt || fail "IN-TOL: the resistor is not reported under
      its model name 'resmod'" intol.rpt
grep -q 'capmod (1)' intol.rpt || fail "IN-TOL: the capacitor is not reported under
      its model name 'capmod'" intol.rpt
grep -q 'Number of nets: 3 ' intol.rpt || fail "IN-TOL: the bulk net is missing --
      the third terminal was not wired" intol.rpt
! grep -q 'disconnected node: sub' intol.rpt || fail "IN-TOL: the bulk net is
      reported disconnected although a device terminal drives it" intol.rpt
echo "IN-TOL   : resmod/capmod named, 3 nets, bulk wired, 0.00638% inside the"
echo "           deck's 1% => MATCH"

# ---- (2) proven-negative: outside the declared tolerance still fails -------
run_lvs lay.cir sch_outtol.sp outtol
! matched outtol || fail "OUT-TOL: a 15.8% delta matched -- the fix is behaving as
      a blanket pass, not as a tolerance" outtol.rpt
grep -q 'cutoff=1%' outtol.rpt || fail "OUT-TOL: the property error does not report
      the deck's declared 1% cutoff, so the tolerance still is not bound" outtol.rpt
echo "OUT-TOL  : 15.8% delta => still MISMATCH, reported at cutoff=1%"

# ---- (3) positive control for the body terminal ----------------------------
run_lvs lay.cir sch_exact.sp bodyok
matched bodyok || fail "BODY-OK: identical geometry with the bulk correctly tied
      did not match" bodyok.rpt
echo "BODY-OK  : identical geometry, bulk tied to the same net => MATCH"

# ---- (4) proven-negative: a mis-tied body terminal must be caught ----------
run_lvs lay_bodyshort.cir sch_exact.sp bodybad
! matched bodybad || fail "BODY-BAD: the resistor's bulk terminal was shorted to
      its own end_b and LVS still matched -- the third terminal is not being
      compared" bodybad.rpt
echo "BODY-BAD : same pair, only the bulk terminal moved => MISMATCH"

# ---- (5) the two-terminal shape is untouched -------------------------------
run_lvs lay2.cir sch2_intol.sp t2in
matched t2in || fail "TWO-TERM: an ordinary two-terminal modeled resistor inside
      tolerance no longer matches" t2in.rpt
run_lvs lay2.cir sch2_outtol.sp t2out
! matched t2out || fail "TWO-TERM: an ordinary two-terminal modeled resistor 15.8%
      out of tolerance now matches" t2out.rpt
grep -q 'cutoff=1%' t2out.rpt || fail "TWO-TERM: the two-terminal device lost its
      declared cutoff" t2out.rpt
echo "TWO-TERM : two-terminal modeled resistor unchanged -- matches inside the"
echo "           tolerance, fails outside it at cutoff=1%"

echo "PASS: a modeled R/C that names a body terminal keeps its model name and"
echo "      wires its third terminal, so the PDK deck's per-device rules --"
echo "      the declared tolerance among them -- actually bind, while a"
echo "      mis-tied bulk and an out-of-tolerance geometry both still fail."
exit 0
