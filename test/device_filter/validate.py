#!/usr/bin/env python3
"""Validate the vibeic-fork B4 declarative device/dummy filter.

Usage:  validate.py <case> <report.json>
        case in {plain, filtered, neg_real, neg_small, overbroad}

A device filter RELAXES what LVS compares, so the interesting assertions are
the ones that prove it cannot hide a defect:

  * the removal count must be EXACT (2 fillers in the schematic + 5 in the
    layout = 7), not "about right" -- an off-by-one predicate changes it;
  * a missing REAL device must still MISMATCH even with the filter active;
  * a missing device that merely RESEMBLES a dummy -- same model, 3f, just
    above the 2f threshold -- must still MISMATCH, which is the sharp case: a
    filter even slightly too wide swallows it and the defect disappears;
  * whenever a filter ran, the report must SAY so, including on the runs that
    still mismatch.  A relaxation that is invisible in the machine report is
    the failure mode this whole feature has to avoid.

The verdict read here is the structured `verdict` field, not a text phrase.
"""
import json
import sys


def die(msg):
    print("  FAIL:", msg)
    sys.exit(1)


EXPECT_RULE = {"model": "c", "property": "value", "op": "lt", "value": 2e-15}
EXPECT_REMOVED = 7   # 2 fillers in sch + 5 in lay


def check_filter_block(d, expect_active):
    fd = d.get("filtered_devices")
    if fd is None:
        die("report has no `filtered_devices` block -- filtering would be invisible")
    if not isinstance(fd, dict) or "total" not in fd or "rules" not in fd:
        die(f"`filtered_devices` malformed: {fd}")
    rules = fd["rules"]

    if not expect_active:
        if fd["total"] != 0 or rules:
            die(f"no filter was declared but the report claims {fd}")
        return fd

    if len(rules) != 1:
        die(f"expected exactly one filter rule, got {rules}")
    r = rules[0]
    for k, v in EXPECT_RULE.items():
        if r.get(k) != v:
            die(f"rule field {k!r} is {r.get(k)!r}, expected {v!r}")
    if r.get("removed") != EXPECT_REMOVED:
        die(f"filter removed {r.get('removed')} instance(s), expected exactly "
            f"{EXPECT_REMOVED} (2 schematic fillers + 5 layout fillers)")
    if fd["total"] != EXPECT_REMOVED:
        die(f"filtered_devices.total is {fd['total']}, expected {EXPECT_REMOVED}")
    return fd


def main():
    case, path = sys.argv[1], sys.argv[2]
    with open(path) as f:
        d = json.load(f)
    verdict = d.get("verdict")

    if case == "plain":
        if verdict != "mismatch":
            die(f"plain: fillers-only difference should MISMATCH without a "
                f"filter, got {verdict!r}")
        check_filter_block(d, expect_active=False)
        print("  ok  plain: verdict=mismatch, no filter declared, "
              "filtered_devices.total=0")

    elif case == "filtered":
        if verdict != "match":
            die(f"filtered: fillers-only difference should MATCH once the "
                f"fillers are dropped, got {verdict!r}")
        check_filter_block(d, expect_active=True)
        print(f"  ok  filtered: verdict=match, exactly {EXPECT_REMOVED} filler "
              "instance(s) removed by the declared rule")

    elif case in ("neg_real", "neg_small"):
        what = ("the real 10f capacitor" if case == "neg_real"
                else "the 3f capacitor just above the threshold")
        if verdict != "mismatch":
            die(f"{case}: {what} is MISSING but the filter turned the compare "
                f"into {verdict!r} -- the filter HID A REAL DEFECT")
        # The filter must still have run, and still be reported.
        fd = check_filter_block(d, expect_active=True)
        print(f"  ok  {case}: {what} missing -> verdict=mismatch, and the "
              f"{fd['total']} filtered fillers are still reported  [no hiding]")

    elif case == "overbroad":
        if verdict == "match":
            die("overbroad: a filter with no property predicate produced a "
                "MATCH -- the blanket spec relaxed the comparison")
        check_filter_block(d, expect_active=False)
        print("  ok  overbroad: predicate-less spec rejected, nothing filtered, "
              "verdict still mismatch")
    else:
        die(f"unknown case {case!r}")


if __name__ == "__main__":
    main()
