#!/usr/bin/env python3
"""vibeic fork (E1) regression validator for the structured LVS JSON report.

Usage:
    validate.py <report.json> <assertion> [<assertion> ...]

Each <assertion> is  <dotted.path><op><value>  where <op> is one of
== != > < >= <= .  The dotted path indexes into the parsed JSON object,
e.g.  summary.devices.ckt1 .  String comparisons only support == / != .

This asserts, unconditionally, that the emitted file is (a) valid JSON and
(b) conforms to the E1 schema -- a top-level object with a machine verdict,
summary counts, and a per-cell "cells" list.  If any assertion fails, or the
file is not parseable, the script exits non-zero.  This is exactly what makes
the JSON verdict unfakeable: a mismatch can never be mis-read as a match,
because there is a single typed field to read instead of a text line to scrape.
"""
import json
import sys
import re

VALID_VERDICTS = {"match", "mismatch", "unknown"}


def die(msg):
    print(f"VALIDATE FAIL: {msg}")
    sys.exit(1)


def get_path(obj, path):
    cur = obj
    for part in path.split("."):
        if isinstance(cur, dict):
            if part not in cur:
                die(f"path '{path}' missing key '{part}'")
            cur = cur[part]
        else:
            die(f"path '{path}' cannot descend into non-object at '{part}'")
    return cur


def check_schema(obj):
    if not isinstance(obj, dict):
        die("top-level JSON is not an object")
    for k in ("verdict", "verdict_reason", "summary", "cells"):
        if k not in obj:
            die(f"top-level object missing required key '{k}'")
    if obj["verdict"] not in VALID_VERDICTS:
        die(f"verdict '{obj['verdict']}' not in {VALID_VERDICTS}")
    if not isinstance(obj["verdict_reason"], str):
        die("verdict_reason is not a string")
    s = obj["summary"]
    if not isinstance(s, dict):
        die("summary is not an object")
    for grp in ("devices", "nets", "unmatched_nets", "unmatched_devices"):
        if grp not in s or not isinstance(s[grp], dict):
            die(f"summary.{grp} missing or not an object")
        for side in ("ckt1", "ckt2"):
            if side not in s[grp] or not isinstance(s[grp][side], int):
                die(f"summary.{grp}.{side} missing or not an int")
    if not isinstance(s.get("property_error_count"), int):
        die("summary.property_error_count missing or not an int")
    for lk in ("property_error_cells", "failed_subcells"):
        if not isinstance(s.get(lk), list):
            die(f"summary.{lk} missing or not a list")
    if not isinstance(obj["cells"], list):
        die("cells is not a list")


def apply_assertion(obj, a):
    m = re.match(r"^(.*?)(==|!=|>=|<=|>|<)(.*)$", a)
    if not m:
        die(f"malformed assertion '{a}'")
    path, op, rhs = m.group(1), m.group(2), m.group(3)
    lhs = get_path(obj, path)
    # numeric compare when possible
    try:
        lval = float(lhs)
        rval = float(rhs)
        numeric = True
    except (TypeError, ValueError):
        lval, rval, numeric = str(lhs), str(rhs), False
    if op in (">", "<", ">=", "<=") and not numeric:
        die(f"assertion '{a}' needs numeric operands, got '{lhs}'")
    ok = {
        "==": lambda: (str(lhs) == rhs) if not numeric else (lval == rval),
        "!=": lambda: (str(lhs) != rhs) if not numeric else (lval != rval),
        ">": lambda: lval > rval,
        "<": lambda: lval < rval,
        ">=": lambda: lval >= rval,
        "<=": lambda: lval <= rval,
    }[op]()
    if not ok:
        die(f"assertion '{a}' FAILED (actual {path} = {lhs!r})")
    print(f"  ok: {a}  (actual {path} = {lhs!r})")


def main():
    if len(sys.argv) < 2:
        die("usage: validate.py <report.json> [assertion ...]")
    fn = sys.argv[1]
    try:
        with open(fn) as f:
            obj = json.load(f)
    except json.JSONDecodeError as e:
        die(f"{fn} is not valid JSON: {e}")
    except OSError as e:
        die(f"cannot open {fn}: {e}")
    check_schema(obj)
    print(f"  schema ok: verdict={obj['verdict']!r}")
    for a in sys.argv[2:]:
        apply_assertion(obj, a)


if __name__ == "__main__":
    main()
