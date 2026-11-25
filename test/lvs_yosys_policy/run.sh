#!/bin/bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
NETGEN_BIN="${1:-${NETGEN:-netgen}}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$HERE"/{first.v,second.v,policy.tcl} "$WORK/"
cd "$WORK"
"$NETGEN_BIN" -batch source policy.tcl > policy.log 2>&1 || { cat policy.log; exit 1; }
for line in 'Final result: Circuits match uniquely.' 'LVS Done.' 'POLICY PASS'; do
    grep -Fxq "$line" policy.log || { cat policy.log; exit 1; }
done
cmp <(grep '^Final result:' policy.log) <(grep '^Final result:' policy.out)
echo 'PASS: -yosys applies to newly read Verilog only and restores the previous policy.'
