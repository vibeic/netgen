#!/bin/bash
#
# Regression: PERC-lite ERC checks -- vibeic fork enhancements F1 + F2.
#
# netgen builds the full connectivity graph for LVS but exposed no ERC pass
# over it.  F1/F2 add `netgen::erc floating|welltie <cell>`:
#   F1 floating : an internal signal net wired to fewer than two device
#                 terminals (a dangling net / floating gate with no
#                 driver+load path).  Ports and global rails are excluded.
#   F2 welltie  : a device body/bulk terminal not tied to a power/ground
#                 rail (a cell port or a global) -- productizes the manual
#                 NMOS.bulk->VSS / PMOS.bulk->VDD normalization step.
#
# The command returns a MACHINE-READABLE Tcl list of violation records
# (empty list == clean) AND prints a one-line "N violation(s)" summary.
#
# GATE (FAIL->PASS + proven-negative + unfakeable):
#   (F1a) CLEAN   inverter chain          => floating: 0 violations, [] list.
#   (F1b) FLOAT   one gate on a dead net  => floating: 1 violation naming the
#                                            exact dangling net "dang".
#   (F2a) CLEAN   bulks tied to rails     => welltie: 0 violations, [] list.
#   (F2b) BAD     bulks on internal net   => welltie: 2 violations naming the
#                                            un-tied body net "body".
#   INVARIANT: for EVERY case the machine list length == the text summary
#              count (the machine verdict can never disagree with the text).
#   The CLEAN fixtures are the repaired versions of the corrupted ones, so
#   the check flips clean<->flagged in both directions -- it cannot be a
#   constant "always clean" or "always flag".
#
# chip/PDK-agnostic; generic device model names only (NDA-clean).
#
# Usage:  ./run.sh [NETGEN_BIN]     (must be the PATCHED netgen)
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
NETGEN_BIN="${1:-${NETGEN:-netgen}}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$HERE"/*.spice "$WORK"/
cd "$WORK" || exit 2

fail() { echo "FAIL: $1"; exit 1; }

# Run one ERC check.  Emits, on stdout:
#   ERC <check> (<cell>): N violation(s)   <- printed by the C command
#   LIST=<len>=<tcl-list>                  <- printed by the probe
run_erc() {   # <fixture> <check> <cell>
   cat > probe.tcl <<EOF
readnet spice $1
set r [erc $2 $3]
puts "LIST=[llength \$r]=\$r"
EOF
   "$NETGEN_BIN" -batch source probe.tcl 2>/dev/null
}

# Assert: text-summary count and machine-list length agree AND equal <want>,
# and (optionally) the list mentions <substr>.
check_case() {   # <label> <fixture> <check> <cell> <want> <substr>
   local label="$1" fixture="$2" chk="$3" cell="$4" want="$5" substr="$6"
   local out textcount listlen list
   out="$(run_erc "$fixture" "$chk" "$cell")"
   textcount="$(printf '%s\n' "$out" | sed -n 's/^ERC .*: \([0-9]\{1,\}\) violation.*/\1/p' | tail -1)"
   listlen="$(printf '%s\n'  "$out" | sed -n 's/^LIST=\([0-9]\{1,\}\)=.*/\1/p' | tail -1)"
   list="$(printf '%s\n'     "$out" | sed -n 's/^LIST=[0-9]\{1,\}=//p' | tail -1)"
   [ -n "$textcount" ] || fail "$label: no ERC text summary emitted (bad output: $out)"
   [ -n "$listlen" ]   || fail "$label: no machine LIST emitted (bad output: $out)"
   [ "$textcount" = "$listlen" ] || \
      fail "$label: machine list length ($listlen) disagrees with text count ($textcount)"
   [ "$listlen" = "$want" ] || \
      fail "$label: expected $want violation(s), got $listlen (list: $list)"
   if [ -n "$substr" ]; then
      case "$list" in
         *"$substr"*) : ;;
         *) fail "$label: violation list does not name '$substr' (list: $list)" ;;
      esac
   fi
   echo "  ok  $label: $chk/$cell => $listlen violation(s) [list==text]${substr:+, names '$substr'}"
}

echo "== F1 floating-net ERC =="
check_case "F1a CLEAN" erc_clean.spice floating invchain 0 ""
check_case "F1b FLOAT" erc_float.spice floating invchain 1 "dang"

echo "== F2 well-tie ERC =="
check_case "F2a CLEAN" erc_clean.spice        welltie invchain 0 ""
check_case "F2b BAD"   erc_welltie_bad.spice  welltie inv      2 "body"

echo "PASS: PERC-lite ERC (F1 floating + F2 well-tie) -- clean fixtures report"
echo "      0 violations, corrupted fixtures localize the exact net/instance,"
echo "      and the machine list length always agrees with the text summary."
