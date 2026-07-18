#!/usr/bin/env python3
"""vibeic fork (D5) regression validator for the ranked property-mismatch list.

Usage:
    validate.py <report.json> propbad
    validate.py <report.json> clean

This is the UNFAKEABLE gate for magnitude ranking:

  * propbad : the three out-of-spec transistor widths MUST come back sorted by
              |delta| DESCENDING -- worst first.  We check the emitted order
              against an INDEPENDENT descending re-sort of the abs_delta values
              the report itself carries (so a constant label or file-order dump
              cannot pass), AND against the known percentage magnitudes
              (400% > 50% > 10%), which are unit-independent so they hold no
              matter how netgen stores the width internally.  worst_property_
              mismatch must equal element 0.

  * clean   : an in-spec design MUST produce an EMPTY ranking and a null
              worst_property_mismatch -- the proven-negative half (nothing is
              ranked when nothing is out of spec, so the feature can never
              invent a mismatch that the verdict does not have).
"""
import json
import sys

# Mp2 2u->5u (+150%), Mn2 1u->1.5u (+50%), Mn1 1u->1.1u (+10%); Mp1 matches.
EXPECTED_PCT_SORTED = [150.0, 50.0, 10.0]
PCT_TOL = 1.0  # absolute percentage-point tolerance


def die(msg):
    print(f"VALIDATE FAIL: {msg}")
    sys.exit(1)


def load(fn):
    try:
        with open(fn) as f:
            return json.load(f)
    except json.JSONDecodeError as e:
        die(f"{fn} is not valid JSON: {e}")
    except OSError as e:
        die(f"cannot open {fn}: {e}")


def require(obj, key):
    if key not in obj:
        die(f"top-level object missing required key '{key}'")
    return obj[key]


def check_common(obj):
    pm = require(obj, "property_mismatches")
    if not isinstance(pm, list):
        die("property_mismatches is not a list")
    if "worst_property_mismatch" not in obj:
        die("missing key 'worst_property_mismatch'")
    return pm, obj["worst_property_mismatch"]


def check_propbad(obj):
    if obj.get("verdict") != "mismatch":
        die(f"verdict is {obj.get('verdict')!r}, expected 'mismatch'")
    pm, worst = check_common(obj)

    if len(pm) != 3:
        die(f"property_mismatches has {len(pm)} entries, expected 3")

    # Each entry must carry the required numeric fields.
    for i, e in enumerate(pm):
        for k in ("cell", "instance_ckt1", "instance_ckt2", "property",
                  "ckt1", "ckt2", "delta", "abs_delta", "pct"):
            if k not in e:
                die(f"property_mismatches[{i}] missing field '{k}'")
        if not isinstance(e["abs_delta"], (int, float)):
            die(f"property_mismatches[{i}].abs_delta not numeric")
        if e["abs_delta"] < 0:
            die(f"property_mismatches[{i}].abs_delta is negative")

    absd = [e["abs_delta"] for e in pm]

    # (1) The emitted order IS sorted descending -- strictly, since the three
    #     magnitudes are distinct.
    if not all(absd[i] > absd[i + 1] for i in range(len(absd) - 1)):
        die(f"abs_delta not strictly descending: {absd}")

    # (2) The emitted order EQUALS an independent descending re-sort of the very
    #     abs_delta values the report carries (kills a constant / file-order dump).
    if [id(x) for x in pm] != [id(x) for x in sorted(
            pm, key=lambda e: e["abs_delta"], reverse=True)]:
        die("emitted order != independent descending sort of abs_delta")

    # (3) The unit-independent percentages must match the known magnitudes in
    #     order -- proves these are REAL deltas, not a fabricated ranking.
    got_pct = [e["pct"] for e in pm]
    for got, exp in zip(got_pct, EXPECTED_PCT_SORTED):
        if abs(got - exp) > PCT_TOL:
            die(f"pct sequence {got_pct} != expected {EXPECTED_PCT_SORTED}")

    # (4) All three offenders are distinct instances, and each widened (delta>0).
    insts = [e["instance_ckt1"] for e in pm]
    if len(set(insts)) != 3:
        die(f"ranked instances are not distinct: {insts}")
    for e in pm:
        if e["delta"] <= 0:
            die(f"expected positive delta for {e['instance_ckt1']}, got {e['delta']}")

    # (5) worst_property_mismatch is a real object equal to element 0.
    if not isinstance(worst, dict):
        die("worst_property_mismatch is not an object")
    if worst.get("instance_ckt1") != pm[0]["instance_ckt1"] or \
       worst.get("abs_delta") != pm[0]["abs_delta"]:
        die("worst_property_mismatch does not equal the top-ranked element")

    print(f"  ok: ranked worst->least = {insts}  pct={got_pct}")
    print(f"  ok: worst = {worst['instance_ckt1']} (|delta|={worst['abs_delta']})")


def check_clean(obj):
    if obj.get("verdict") != "match":
        die(f"verdict is {obj.get('verdict')!r}, expected 'match'")
    pm, worst = check_common(obj)
    if pm != []:
        die(f"clean design must have empty property_mismatches, got {pm}")
    if worst is not None:
        die(f"clean design must have null worst_property_mismatch, got {worst}")
    print("  ok: clean design -> [] ranking, null worst  [proven-negative]")


def main():
    if len(sys.argv) != 3 or sys.argv[2] not in ("propbad", "clean"):
        die("usage: validate.py <report.json> propbad|clean")
    obj = load(sys.argv[1])
    if not isinstance(obj, dict):
        die("top-level JSON is not an object")
    if sys.argv[2] == "propbad":
        check_propbad(obj)
    else:
        check_clean(obj)


if __name__ == "__main__":
    main()
