#!/usr/bin/env python3
"""Validate the vibeic-fork G1 short/open localization JSON (netgen -json).

Usage:  validate.py <report.json> <case>     case in {good, short, open}

Asserts the machine `shorts` / `opens` arrays AND the top-level verdict, and
that every localized fault names the expected specific nets + a bridge fanout.
Exits non-zero (and prints FAIL) on any mismatch.
"""
import json
import sys


def die(msg):
    print("  FAIL:", msg)
    sys.exit(1)


def netset(entry, key):
    return set(entry.get(key, []))


def main():
    path, case = sys.argv[1], sys.argv[2]
    with open(path) as f:
        d = json.load(f)  # parseability is itself part of the gate

    verdict = d.get("verdict")
    shorts = d.get("shorts")
    opens = d.get("opens")
    if shorts is None or opens is None:
        die("report is missing the `shorts`/`opens` arrays entirely")
    if not isinstance(shorts, list) or not isinstance(opens, list):
        die("`shorts`/`opens` are not arrays")

    if case == "good":
        if verdict != "match":
            die(f"good: verdict should be match, got {verdict!r}")
        if shorts:
            die(f"good: expected no shorts, got {shorts}")
        if opens:
            die(f"good: expected no opens, got {opens}")
        print("  ok  good: verdict=match, shorts=[], opens=[]")

    elif case == "short":
        if verdict != "mismatch":
            die(f"short: verdict should be mismatch, got {verdict!r}")
        if opens:
            die(f"short: expected no opens, got {opens}")
        if len(shorts) != 1:
            die(f"short: expected exactly one short, got {shorts}")
        s = shorts[0]
        if netset(s, "ckt1_nets") != {"na", "nb"}:
            die(f"short: ckt1_nets should be {{na,nb}}, got {s.get('ckt1_nets')}")
        if netset(s, "ckt2_nets") != {"nab"}:
            die(f"short: ckt2_nets should be {{nab}}, got {s.get('ckt2_nets')}")
        if not s.get("bridge"):
            die("short: bridge fanout is empty (no localized bridging device)")
        print("  ok  short: verdict=mismatch, nets {na,nb} -> {nab}, "
              f"bridge={s['bridge']}")

    elif case == "open":
        if verdict != "mismatch":
            die(f"open: verdict should be mismatch, got {verdict!r}")
        if shorts:
            die(f"open: expected no shorts, got {shorts}")
        if len(opens) != 1:
            die(f"open: expected exactly one open, got {opens}")
        o = opens[0]
        if netset(o, "ckt1_nets") != {"nab"}:
            die(f"open: ckt1_nets should be {{nab}}, got {o.get('ckt1_nets')}")
        if netset(o, "ckt2_nets") != {"na", "nb"}:
            die(f"open: ckt2_nets should be {{na,nb}}, got {o.get('ckt2_nets')}")
        if not o.get("bridge"):
            die("open: bridge fanout is empty")
        print("  ok  open: verdict=mismatch, net {nab} -> {na,nb}, "
              f"bridge={o['bridge']}")
    else:
        die(f"unknown case {case!r}")


if __name__ == "__main__":
    main()
