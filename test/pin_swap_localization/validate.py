#!/usr/bin/env python3
"""Validate the vibeic-fork A10 near-miss / swapped-pin localization.

Usage:  validate.py <case> <report.json>     case in {swap, good, notswap}

"Top level cell failed pin matching" does not say which pins failed, and the
machine report carried nothing at all.  A10 adds a `pin_mismatches` array whose
entries name the uncorresponded top-level pins and classify them: "swap" when
both circuits carry the SAME pin names and only the pairing is wrong, and
"unmatched" when the port sets genuinely differ.

The classification is the part worth guarding.  "Swap" is a specific claim, so
the gate checks the label as well as the names: `notswap` renames a port so the
sets really do differ, and a classifier that stamps every pin failure "swap"
passes the other two cases but fails that one.  `good` is the proven-negative
on the whole feature -- a matching design must report nothing.
"""
import json
import sys


def die(msg):
    print("  FAIL:", msg)
    sys.exit(1)


def main():
    case, path = sys.argv[1], sys.argv[2]
    with open(path) as f:
        d = json.load(f)  # parseability is itself part of the gate

    verdict = d.get("verdict")
    pm = d.get("pin_mismatches")
    if pm is None:
        die("report has no `pin_mismatches` array")
    if not isinstance(pm, list):
        die("`pin_mismatches` is not an array")

    if case == "good":
        if verdict != "match":
            die(f"good: verdict should be match, got {verdict!r}")
        if pm:
            die(f"good: a matching design reported pin faults {pm}")
        print("  ok  good: verdict=match, pin_mismatches=[]  [proven-negative]")
        return

    if verdict != "mismatch":
        die(f"{case}: verdict should be mismatch, got {verdict!r}")
    if len(pm) != 1:
        die(f"{case}: expected exactly one pin-fault entry, got {pm}")
    e = pm[0]
    c1 = set(e.get("ckt1_pins", []))
    c2 = set(e.get("ckt2_pins", []))
    kind = e.get("kind")

    if case == "swap":
        if kind != "swap":
            die(f"swap: kind should be 'swap', got {kind!r}")
        if c1 != {"P1", "P2"}:
            die(f"swap: ckt1_pins should be {{P1,P2}}, got {sorted(c1)}")
        if c2 != {"P1", "P2"}:
            die(f"swap: ckt2_pins should be {{P1,P2}}, got {sorted(c2)}")
        # P3 corresponded correctly and must not be dragged in.
        if "P3" in c1 or "P3" in c2:
            die("swap: P3 corresponded but was reported as a fault")
        print(f"  ok  swap: kind=swap, pins {sorted(c1)} on both sides, "
              "P3 excluded")

    elif case == "notswap":
        if kind == "swap":
            die("notswap: port sets genuinely differ but were labeled a swap")
        if kind != "unmatched":
            die(f"notswap: kind should be 'unmatched', got {kind!r}")
        if c1 == c2:
            die(f"notswap: sets should differ, both are {sorted(c1)}")
        print(f"  ok  notswap: kind=unmatched, ckt1 {sorted(c1)} vs ckt2 "
              f"{sorted(c2)}  [not mislabeled a swap]")
    else:
        die(f"unknown case {case!r}")


if __name__ == "__main__":
    main()
