#!/usr/bin/env python3
"""Validate the vibeic-fork E4 partition-refinement debug trace.

Usage:  validate.py <case> <stderr-log> [report.json]
        case in {mixed, good, off}

Stock netgen tells you the netlists do not match and prints the surviving
illegal class, but not HOW the refinement arrived there -- so "why did these
two nets never separate" is answered by reading netcmp.c rather than by
running the tool.  E4 adds NETCMP_DEBUG=1: Iterate() narrates every refinement
pass and, at the fixpoint, names the nets left in each unresolved class with
the fanout degree that failed to separate them.

A debug dump is easy to fake, so this gate never trusts the trace on its own.
It ties the trace to state the trace does not own:

  * the nets named in the unresolved class must EQUAL the nets the JSON report
    independently localizes as shorts/opens -- the trace lives in C (netcmp.c),
    the report is built in Tcl from the badnets structure, so agreement means
    the trace really is reading the partition the verdict came from;
  * each net's fanout DEGREE in the trace must equal that net's total terminal
    count in the report's fragments/bridge fanout -- a second, numeric tie
    between the two sides that a constant string cannot satisfy;
  * the iteration counter must actually advance, and the class census must be
    self-consistent (an unresolved class is listed iff the count is non-zero).

`good` is the proven-negative on the ANALYSIS (a clean design converges with
zero unresolved classes and no class dump); `off` is the proven-negative on
the INSTRUMENTATION (with NETCMP_DEBUG unset nothing is emitted anywhere, so
normal runs and their logs/JSON stay byte-for-byte unpolluted).
"""
import json
import re
import sys
from collections import Counter

ITER_RE = re.compile(
    r"NETCMP_DEBUG: iteration (\d+): element classes = (\d+), "
    r"net classes = (\d+), new fractures = (\d+), illegal net classes = (\d+)")
CONV_RE = re.compile(
    r"NETCMP_DEBUG: converged after (\d+) iteration\(s\); "
    r"unresolved net classes: (\d+)")
CLASS_RE = re.compile(
    r"NETCMP_DEBUG: unresolved class \((\d+) nets\) "
    r"ckt1 = \{([^}]*)\} ckt2 = \{([^}]*)\}")
NET_RE = re.compile(r"(\S+)\((\d+)\)")


def die(msg):
    print("  FAIL:", msg)
    sys.exit(1)


def parse_nets(blob):
    """'na1(2) nb1(2)' -> {'na1': 2, 'nb1': 2}"""
    return {m.group(1): int(m.group(2)) for m in NET_RE.finditer(blob)}


def report_net_degrees(d):
    """Total terminal count per net, taken from the JSON localization."""
    deg = {}
    for entry in d.get("shorts", []) + d.get("opens", []):
        for frag in entry.get("fragments", []):
            deg[frag["net"]] = sum(c for _, _, c in frag["fanout"])
        # `bridge` is the collapsed side; its net list is whichever side has
        # exactly one net (the merged net for a short, the source for an open).
        for key in ("ckt1_nets", "ckt2_nets"):
            nets = entry.get(key, [])
            if len(nets) == 1 and nets[0] not in deg:
                deg[nets[0]] = sum(c for _, _, c in entry.get("bridge", []))
    return deg


def main():
    case = sys.argv[1]
    log = open(sys.argv[2]).read()

    if case == "off":
        n = log.count("NETCMP_DEBUG")
        if n:
            die(f"NETCMP_DEBUG is unset but {n} debug line(s) were emitted")
        print("  ok  off: NETCMP_DEBUG unset -> no trace anywhere "
              "[instrumentation is opt-in]")
        return

    iters = ITER_RE.findall(log)
    convs = CONV_RE.findall(log)
    classes = CLASS_RE.findall(log)
    if not iters:
        die("no 'iteration N:' trace lines -- the refinement was not narrated")
    if not convs:
        die("no 'converged after N iteration(s)' line")
    if int(iters[0][0]) < 1:
        die("iteration counter did not start at 1")
    if max(int(i[0]) for i in iters) < 2:
        die("only one refinement pass was traced (counter never advanced)")

    # Census self-consistency: a class dump appears iff a run reported one.
    if any(int(c[1]) > 0 for c in convs) != bool(classes):
        die(f"census disagrees with the dump: unresolved counts "
            f"{[c[1] for c in convs]} vs {len(classes)} class line(s)")

    if case == "good":
        if any(int(c[1]) != 0 for c in convs):
            die(f"clean design reported unresolved classes {[c[1] for c in convs]}")
        if classes:
            die(f"clean design dumped an unresolved class: {classes}")
        print(f"  ok  good: {len(iters)} refinement pass(es) traced, converged "
              "with 0 unresolved classes, no class dump  [proven-negative]")
        return

    # ---- mixed: the trace must agree with the independent JSON report ----
    d = json.load(open(sys.argv[3]))
    if d.get("verdict") != "mismatch":
        die(f"mixed: verdict should be mismatch, got {d.get('verdict')!r}")
    if not classes:
        die("mixed: a failing compare dumped no unresolved class")

    # Every dumped class must be identical (same fixpoint, re-reported).
    if len(set(classes)) != 1:
        die(f"mixed: inconsistent unresolved-class dumps: {set(classes)}")
    count, c1blob, c2blob = classes[0]
    d1, d2 = parse_nets(c1blob), parse_nets(c2blob)
    if len(d1) + len(d2) != int(count):
        die(f"mixed: class claims {count} nets but names {len(d1)+len(d2)}")

    traced = set(d1) | set(d2)
    reported = set()
    for entry in d.get("shorts", []) + d.get("opens", []):
        reported |= set(entry.get("ckt1_nets", [])) | set(entry.get("ckt2_nets", []))
    if traced != reported:
        die(f"mixed: the C trace names {sorted(traced)} but the JSON report "
            f"localizes {sorted(reported)} -- trace and verdict disagree")

    # Numeric tie: trace fanout degree == report terminal count, per net.
    rdeg = report_net_degrees(d)
    tdeg = {**d1, **d2}
    for net, deg in sorted(tdeg.items()):
        if net not in rdeg:
            die(f"mixed: net {net!r} in the trace has no fanout in the report")
        if rdeg[net] != deg:
            die(f"mixed: net {net!r} fanout degree {deg} in the C trace but "
                f"{rdeg[net]} terminals in the JSON report")

    # The degrees must also carry the fault: the merged net is the sum of the
    # nets that merged, the split fragments sum to the source.
    for entry in d.get("shorts", []) + d.get("opens", []):
        many = entry["ckt1_nets"] if len(entry["ckt1_nets"]) > 1 else entry["ckt2_nets"]
        one = entry["ckt2_nets"] if len(entry["ckt1_nets"]) > 1 else entry["ckt1_nets"]
        if sum(tdeg[n] for n in many) != tdeg[one[0]]:
            die(f"mixed: traced degrees {[ (n,tdeg[n]) for n in many]} do not "
                f"sum to {one[0]}({tdeg[one[0]]})")

    print(f"  ok  mixed: {len(iters)} refinement pass(es) traced; unresolved "
          f"class names ckt1={sorted(d1)} ckt2={sorted(d2)}")
    print(f"  ok  mixed: trace nets == JSON-localized nets {sorted(reported)} "
          "[C trace agrees with the Tcl verdict]")
    print(f"  ok  mixed: per-net fanout degrees {sorted(tdeg.items())} match "
          "the report's terminal counts and sum across each fault  [conserved]")


if __name__ == "__main__":
    main()
