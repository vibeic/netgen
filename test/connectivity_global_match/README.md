# Regression: connectivity-based global (power/ground) correspondence

Guards the vibeic LVS-fidelity fix in `base/flatten.c`, `base/netcmp.c`,
`base/objlist.h`.

## The bug

netgen matched top-level **global-derived** pins — power/ground nets declared
`.global` and promoted to ports through the hierarchy — **only by name**. When
extraction renames a power net (`VDD` → `VPWR`, `VSS` → `VGND`), the
connectivity partition still matched every net and device (`Netlists match
uniquely`), but the final `MatchPins` step reported the globals as
`**Mismatch**` purely because the names differ:

```
VDD                    |VPWR **Mismatch**
VSS                    |VGND **Mismatch**
Final result: Top level cell failed pin matching.
```

So an otherwise-identical layout failed LVS on a cosmetic power-net rename.

## The fix

`MatchPins` iterates `NodeClasses` — the equivalence classes the connectivity
partition has already proven. Inside that loop, `ob1` (circuit 1) and `ob2`
(circuit 2) sit on the *position-matched* nodes of the **same** class, i.e.
they are already corresponded by device-terminal fanout. The old code still
required their **names** to match.

- `base/objlist.h` — new `PORT_GLOBAL` flag.
- `base/flatten.c` — set `PORT_GLOBAL` at the single site where a global net is
  promoted to a port (`ConvertGlobals`), so the flag reaches every
  global-derived port across the hierarchy.
- `base/netcmp.c` — in `MatchPins`, when the names differ but **both** pins
  carry `PORT_GLOBAL` (and are therefore already corresponded by the
  connectivity partition), accept the match and report
  `... (global, matched by connectivity)` instead of `**Mismatch**`.

**No false-match leak** (§4.05): a global whose device-terminal fanout is *not*
isomorphic is placed in a **different** `NodeClass` by the partition, so `ob1`
and `ob2` are never corresponded in this loop and the name-mismatch path still
fires. The acceptance is strictly gated on an already-established connectivity
correspondence — it never *creates* one.

## Fixtures (chip/PDK-agnostic, generic power/ground names, NDA-clean)

- `sch_flat.spice` — two inverters; globals `VDD`/`VSS`.
- `lay_flat_good.spice` — same topology, globals renamed `VPWR`/`VGND`
  (isomorphic).
- `lay_flat_bad.spice` — globals renamed, **same** device & net counts, but one
  PMOS source tied to the ground global so `VPWR`'s fanout `{Mp0, Mn1}` ≠
  `VDD`'s `{Mp0, Mp1}` (**not** isomorphic).
- `sch_hier.spice` / `lay_hier_good.spice` — the renamed-global case through a
  subcell, exercising the global→port promotion path.

## PASS criteria (`run.sh`, patched netgen)

1. **GOOD flat** — renamed isomorphic globals ⇒ **MATCH** (via connectivity).
2. **PROVEN-NEGATIVE** — renamed globals, identical device/net counts, but a
   non-isomorphic power fanout ⇒ **MISMATCH** (`NET mismatches`).
3. **GOOD hier** — renamed globals promoted through the hierarchy ⇒ **MATCH**.

Stock (unpatched) netgen FAILs (1) and (3) with `failed pin matching`.

## Run

```
./run.sh [NETGEN_BIN]      # NETGEN_BIN must be the patched netgen
```
