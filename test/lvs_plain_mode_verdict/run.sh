#!/bin/bash
#
# Regression: plain-mode (`lvs` with NO -list / -json) must run to completion
# and must print the SAME verdict bytes to stdout as it writes to the report.
#
# Two independent defects, both measured on every LVS run of the 1.5.323 image:
#
#  (1) ABORT.  The fork's G1/G2 + A10 + D5 post-processing calls
#      `netgen::localize_nets $lvs_final` unconditionally, but `lvs_final` was
#      only ever `set` inside the `-list` / `-json` argument branches.  A plain
#      `netgen -batch lvs a b setup.tcl out.rpt` therefore died with
#         can't read "lvs_final": no such variable
#      immediately after printing the verdict -- skipping the localization
#      report, the device-filter log, `netgen::log end` (the fclose() of the
#      report file) and the "LVS Done." completion marker.
#
#  (2) SPLIT.  `netgen::log put` appended a trailing newline via Printf(),
#      which in the TCL_NETGEN build reaches the console ONLY and never the
#      logfile.  `lvs` deliberately emits `log put "\nFinal result: "` with no
#      newline so the verdict text continues on the same line -- true in the
#      report, false on stdout, where the label was orphaned on its own line:
#         Final result:
#         Circuits match uniquely.
#      A consumer reading the transcript sees a bare, unreadable label.
#
# The two are INDEPENDENT: fixing (1) alone leaves the split in place (the
# split is produced at the `log put` on the verdict label, well before the
# statement that aborted).  This gate therefore checks both, separately.
#
# GATE (FAIL->PASS, both verdict directions, report-format-invariance):
#   PLAIN/match    : exit clean, no Tcl error text, "LVS Done." printed,
#                    stdout carries ONE "Final result: <text>" line with a
#                    NON-EMPTY verdict, and no bare "Final result:" line.
#   PLAIN/mismatch : same structural gates; verdict is NOT "match uniquely"
#                    (a mismatch is never allowed to read as a match).
#   AGREEMENT      : the "Final result:" line on stdout is byte-identical to
#                    the "Final result:" line in the report, in BOTH cases --
#                    stdout and the report can no longer disagree.
#   REPORT SHAPE   : the report still carries the single-line
#                    "Final result: <text>" that downstream classifiers read
#                    (this fix must never reshape the report).
#   JSON           : -json still produces a valid JSON report whose verdict
#                    agrees with the text verdict -- the populated-lvs_final
#                    path is unchanged by the plain-mode initialisation.
#
# chip/PDK-agnostic; generic SPICE MOSFET model names only (NDA-clean).
#
# Usage:  ./run.sh [NETGEN_BIN]     (must be the PATCHED netgen)
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
NETGEN_BIN="${1:-${NETGEN:-netgen}}"
PYTHON="${PYTHON:-python3}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$HERE"/*.spice "$HERE"/setup.tcl "$WORK"/
cd "$WORK" || exit 2

fail() { echo "FAIL: $1"; exit 1; }

# Extract the single "Final result:" line from a file (verbatim, no trimming).
final_line() { grep -m1 '^Final result:' "$1"; }

run_plain() {   # $1 = layout netlist basename, $2 = tag
   "$NETGEN_BIN" -batch lvs "sch.spice dut" "$1.spice dut" setup.tcl \
      "$2.rpt" > "$2.out" 2>&1
}

for case_spec in "lay_match:match:1" "lay_mismatch:mismatch:0"; do
   lay="${case_spec%%:*}"
   rest="${case_spec#*:}"
   tag="${rest%%:*}"
   want_match="${rest##*:}"

   run_plain "$lay" "$tag"

   # (1) the abort must be gone -- no Tcl error, and the proc must reach its end.
   if grep -q 'no such variable' "$tag.out"; then
      fail "$tag: netgen still aborts with an unset-variable Tcl error"
   fi
   if grep -q 'while executing' "$tag.out"; then
      fail "$tag: netgen stdout still carries a Tcl stack trace"
   fi
   if ! grep -q '^LVS Done\.$' "$tag.out"; then
      fail "$tag: 'LVS Done.' missing -- lvs did not run to completion"
   fi
   [ -s "$tag.rpt" ] || fail "$tag: report $tag.rpt is empty or absent"

   # (2) the verdict must be ONE line, label and text together, on stdout.
   if grep -qx 'Final result:[[:space:]]*' "$tag.out"; then
      fail "$tag: stdout still has a bare 'Final result:' line (verdict split)"
   fi
   nfin=$(grep -c '^Final result:' "$tag.out")
   [ "$nfin" = "1" ] || fail "$tag: expected 1 'Final result:' line on stdout, got $nfin"

   out_line="$(final_line "$tag.out")"
   rpt_line="$(final_line "$tag.rpt")"
   [ -n "$rpt_line" ] || fail "$tag: report carries no 'Final result:' line"

   # verdict text after the label must be non-empty
   case "$out_line" in
      'Final result: '?*) : ;;
      *) fail "$tag: stdout verdict text is empty: [$out_line]" ;;
   esac

   # AGREEMENT: stdout and report must say the same thing, byte for byte.
   [ "$out_line" = "$rpt_line" ] || \
      fail "$tag: stdout and report disagree -- stdout [$out_line] vs report [$rpt_line]"

   # direction: a match must read as a match, a mismatch must NOT.
   if [ "$want_match" = "1" ]; then
      case "$out_line" in
         *"match uniquely"*) : ;;
         *) fail "$tag: expected a unique-match verdict, got [$out_line]" ;;
      esac
      case "$out_line" in
         *"do NOT match"*|*"do not match"*|*"failed"*)
            fail "$tag: clean case reported as a failure: [$out_line]" ;;
      esac
   else
      case "$out_line" in
         'Final result: Circuits match uniquely.')
            fail "$tag: MISMATCH reported as a clean unique match: [$out_line]" ;;
      esac
   fi
   echo "  ok  plain/$tag  -> $out_line"
done

# ---------------------------------------------------------------------------
# The -json path (where lvs_final IS populated) must be unaffected: still a
# valid JSON report, still agreeing with the text verdict.
# ---------------------------------------------------------------------------
"$NETGEN_BIN" -batch lvs "sch.spice dut" "lay_mismatch.spice dut" setup.tcl \
   json_mismatch.json -json > json_mismatch.out 2>&1
grep -q 'no such variable' json_mismatch.out && \
   fail "json: -json path regressed into an unset-variable error"
"$PYTHON" - <<'PY' || exit 1
import json, sys
try:
    d = json.load(open("json_mismatch.json"))
except Exception as exc:
    print("FAIL: json: report is not valid JSON: %s" % exc); sys.exit(1)
v = d.get("verdict")
if v != "mismatch":
    print("FAIL: json: verdict is %r, expected 'mismatch'" % v); sys.exit(1)
PY
echo "  ok  json/mismatch -> valid JSON, verdict=mismatch"

"$NETGEN_BIN" -batch lvs "sch.spice dut" "lay_match.spice dut" setup.tcl \
   json_match.json -json > json_match.out 2>&1
"$PYTHON" - <<'PY' || exit 1
import json, sys
try:
    d = json.load(open("json_match.json"))
except Exception as exc:
    print("FAIL: json: report is not valid JSON: %s" % exc); sys.exit(1)
v = d.get("verdict")
if v != "match":
    print("FAIL: json: verdict is %r, expected 'match'" % v); sys.exit(1)
PY
echo "  ok  json/match    -> valid JSON, verdict=match"

echo "PASS: plain-mode lvs completes, and stdout matches the report verdict."
exit 0
