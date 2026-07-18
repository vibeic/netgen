# Regression: structured (JSON) LVS report — vibeic fork enhancement **E1**

## What it proves

netgen historically emits the LVS verdict only as human text
(`Final result: Circuits match uniquely.` / `... do NOT match ...`). Any
programmatic consumer therefore had to **regex-scrape** that line — the root of
the false-PASS-by-misparse class that the earlier fork verdict fixes
(property-error text `29852b6`, portless guard `29852b6`) had to patch one
string at a time.

**E1** makes the `-json` output an authoritative, machine-readable object:

```json
{
  "verdict": "match" | "mismatch" | "unknown",
  "verdict_reason": "…",
  "summary": {
    "devices":           {"ckt1": N, "ckt2": M},
    "nets":              {"ckt1": N, "ckt2": M},
    "unmatched_nets":    {"ckt1": N, "ckt2": M},
    "unmatched_devices": {"ckt1": N, "ckt2": M},
    "property_error_count": K,
    "property_error_cells": [ … ],
    "failed_subcells":      [ … ]
  },
  "cells": [ … existing per-cell detail … ]
}
```

The `verdict` is derived from netgen's **own** `verify` numeric result
(`_netcmp_verify`: `1` unique match, `-3` property error, `-1` nothing to
compare, `0/-2/-4` not a unique/clean match) computed from the SAME state that
drives the `Final result:` text — it is **never** re-derived by parsing the
text. A mismatch can therefore never be mis-read as a PASS: the consumer reads
one typed field instead of scraping a line.

## Gate (`run.sh`)

| Case | Fixture | Expected verdict | Key JSON assertion |
|------|---------|------------------|--------------------|
| (a) MATCH        | `lay_good.spice`    | `match`    | devices 2/2, nets 4/4, `unmatched_devices` 0 |
| (b) MISMATCH     | `lay_devbad.spice`  | `mismatch` | `unmatched_devices.ckt2 > 0` (names the discrepancy) — **proven-negative, no false-match leak** |
| (c) PROPERTY-ERR | `lay_propbad.spice` | `mismatch` | `property_error_count > 0` — not a bare "match" |

Each case also asserts (1) the emitted file is **valid JSON** conforming to the
E1 schema (`validate.py`), and (2) the JSON verdict **agrees with** the human
`Final result:` text.

Fixtures are chip/PDK-agnostic (generic `pmos`/`nmos` model names, no foundry
tokens). They use identically-named ports/globals so the gate isolates the
E1 reporting change and does **not** depend on any other fork fix.

```
./run.sh [NETGEN_BIN]      # NETGEN_BIN must be the patched netgen (default: netgen)
```
