#!/usr/bin/env python3
"""Validate vibeic-fork G2 open localization + stranded-terminal fragments.

Usage:  validate.py <report.json> <case>     case in {good, mixed}

G1 localized a short or an open by the net-COUNT imbalance of an illegal LVS
class.  That test is blind when a short and an open land in the SAME class:
the merge removes a net and the split adds one back, so both sides carry three
nets and a count comparison sees nothing.  G2 decomposes the class by the
invariant that really holds -- device fanout is CONSERVED across a merge or a
break -- and reports, per fault, the PER-FRAGMENT fanout: the terminals
stranded on each side of the break.

The gate leans on that conservation law, which is what makes it unfakeable:

  * the fragments must be the SPLIT side's nets (ckt1 for a short, ckt2 for an
    open), each with a non-empty fanout;
  * summing the fragments' fanout vectors must reproduce the collapsed side's
    `bridge` vector EXACTLY -- a constant label, a duplicated dump of the whole
    net, or a fabricated fragment all break the sum;
  * no single fragment may carry the whole bridge (that would be no split at
    all), and the fragments must not all be identical, so the attribution is
    demonstrably per-fragment and not the source net repeated.

`good` is the repaired layout: it must localize nothing.
"""
import json
import sys
from collections import Counter


def die(msg):
    print("  FAIL:", msg)
    sys.exit(1)


def vec(fanout):
    """Fanout list [[device, pin, count], ...] as a comparable vector."""
    c = Counter()
    for dev, pin, cnt in fanout:
        c[(dev, pin)] += cnt
    return Counter({k: v for k, v in c.items() if v})


def show(v):
    return "{" + ", ".join(f"{d}/{p}={n}" for (d, p), n in sorted(v.items())) + "}"


def check_fragments(entry, tag, split_key):
    """Assert the per-fragment stranded-terminal report obeys conservation."""
    frags = entry.get("fragments")
    if not frags:
        die(f"{tag}: no `fragments` -- the stranded terminals are not reported")
    if len(frags) < 2:
        die(f"{tag}: expected >=2 fragments, got {len(frags)}")

    names = [f.get("net") for f in frags]
    if set(names) != set(entry.get(split_key, [])):
        die(f"{tag}: fragments name {names}, but the split side "
            f"({split_key}) is {entry.get(split_key)}")

    vecs = []
    for f in frags:
        fv = vec(f.get("fanout", []))
        if not fv:
            die(f"{tag}: fragment {f.get('net')!r} has an empty fanout "
                "(no stranded terminals attributed to it)")
        vecs.append(fv)

    bridge = vec(entry.get("bridge", []))
    if not bridge:
        die(f"{tag}: bridge fanout is empty")

    total = Counter()
    for v in vecs:
        total += v
    if total != bridge:
        die(f"{tag}: CONSERVATION VIOLATED -- fragments sum to {show(total)} "
            f"but the collapsed net carries {show(bridge)}")

    # A fragment holding the entire bridge means nothing actually split.
    for name, v in zip(names, vecs):
        if v == bridge:
            die(f"{tag}: fragment {name!r} carries the whole bridge "
                f"{show(bridge)} -- that is not a split")

    # Exact per-net expectation for this fixture.  Conservation alone is
    # satisfied by any partition of the bridge, so pin the actual terminal
    # split too: only a real attribution puts gate=2,drain=1 on na2 and
    # gate=1,drain=2 on nb2.  (na1/nb1 are symmetric chains by construction,
    # so their fragments legitimately agree -- the asymmetry lives on the
    # open, which is exactly where a fabricated per-side dump would show.)
    for name, v in zip(names, vecs):
        want = EXPECT_FRAGMENT.get(name)
        if want is None:
            die(f"{tag}: unexpected fragment net {name!r}")
        if v != Counter({("nmos", p): n for p, n in want.items()}):
            die(f"{tag}: fragment {name!r} fanout is {show(v)}, expected "
                f"{show(Counter({('nmos', p): n for p, n in want.items()}))}")

    return [(n, show(v)) for n, v in zip(names, vecs)], show(bridge)


# Terminal counts each net really carries in the G2 fixtures (sch.spice /
# lay_mixed.spice), derived by hand from the device list.
EXPECT_FRAGMENT = {
    "na1": {"gate": 1, "drain": 1},   # M1 gate, M2 drain
    "nb1": {"gate": 1, "drain": 1},   # M3 gate, M4 drain
    "na2": {"gate": 2, "drain": 1},   # M5 gate, M6 drain, M7 gate
    "nb2": {"gate": 1, "drain": 2},   # M8 drain, M9 gate, M10 drain
}


def netset(entry, key):
    return set(entry.get(key, []))


def main():
    path, case = sys.argv[1], sys.argv[2]
    with open(path) as f:
        d = json.load(f)  # parseability is itself part of the gate

    verdict = d.get("verdict")
    shorts = d.get("shorts")
    opens = d.get("opens")
    if not isinstance(shorts, list) or not isinstance(opens, list):
        die("report is missing the `shorts`/`opens` arrays")

    if case == "good":
        if verdict != "match":
            die(f"good: verdict should be match, got {verdict!r}")
        if shorts:
            die(f"good: expected no shorts, got {shorts}")
        if opens:
            die(f"good: expected no opens, got {opens}")
        print("  ok  good: verdict=match, shorts=[], opens=[]  [proven-negative]")

    elif case == "mixed":
        if verdict != "mismatch":
            die(f"mixed: verdict should be mismatch, got {verdict!r}")
        # Exactly one short and one open, coexisting in one balanced class.
        if len(shorts) != 1:
            die(f"mixed: expected exactly one short, got {shorts}")
        if len(opens) != 1:
            die(f"mixed: expected exactly one open, got {opens}")
        s, o = shorts[0], opens[0]

        # The short: two schematic nets merged into one layout net.
        if netset(s, "ckt1_nets") != {"na1", "nb1"}:
            die(f"mixed: short ckt1_nets should be {{na1,nb1}}, got {s.get('ckt1_nets')}")
        if netset(s, "ckt2_nets") != {"nab1"}:
            die(f"mixed: short ckt2_nets should be {{nab1}}, got {s.get('ckt2_nets')}")
        # The open: one schematic net split into two layout nets.
        if netset(o, "ckt1_nets") != {"nab2"}:
            die(f"mixed: open ckt1_nets should be {{nab2}}, got {o.get('ckt1_nets')}")
        if netset(o, "ckt2_nets") != {"na2", "nb2"}:
            die(f"mixed: open ckt2_nets should be {{na2,nb2}}, got {o.get('ckt2_nets')}")

        # Direction guard: the short's net count shrinks (2->1), the open's
        # grows (1->2).  A direction-blind classifier collides here.
        if len(netset(s, "ckt1_nets")) <= len(netset(s, "ckt2_nets")):
            die("mixed: short is not a net-count decrease (mislabeled)")
        if len(netset(o, "ckt2_nets")) <= len(netset(o, "ckt1_nets")):
            die("mixed: open is not a net-count increase (mislabeled)")

        # The G2 payload: stranded terminals per fragment, conserved.
        sfr, sbr = check_fragments(s, "mixed/short", "ckt1_nets")
        ofr, obr = check_fragments(o, "mixed/open", "ckt2_nets")

        print("  ok  mixed: short {na1,nb1}->{nab1} AND open {nab2}->{na2,nb2} "
              "coexist in one BALANCED class (3 nets vs 3), direction-aware")
        print(f"  ok  short fragments {sfr} sum to bridge {sbr}  [conserved]")
        print(f"  ok  open  fragments {ofr} sum to bridge {obr}  [conserved]")
    else:
        die(f"unknown case {case!r}")


if __name__ == "__main__":
    main()
