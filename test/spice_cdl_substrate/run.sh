#!/bin/bash
# Bounded native SPICE/CDL reader regression.  Keep raw evidence on request.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
NETGEN_BIN="${1:-${NETGEN:-netgen}}"
if [ -n "${NETGEN_TEST_EVIDENCE_DIR:-}" ]; then
    mkdir -p "$NETGEN_TEST_EVIDENCE_DIR"
    WORK="$(cd "$NETGEN_TEST_EVIDENCE_DIR" && pwd)"
else
    WORK="$(mktemp -d)"
    trap 'rm -rf "$WORK"' EXIT
fi
"${PYTHON:-python3}" "$HERE/validate.py" "$NETGEN_BIN" "$WORK"
