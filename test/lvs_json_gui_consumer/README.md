# lvs_json_gui_consumer — the viewer netgen ships must read the report netgen writes

## The defect

Fork enhancement E1 gave `netgen -batch lvs … -json` an authoritative machine
verdict by changing the report's top-level container from upstream's **array**
of per-cell records to an **object**:

```json
{ "verdict": "match", "verdict_reason": "…", "summary": { … },
  "shorts": [ … ], "opens": [ … ], "cells": [ … per-cell records … ] }
```

The consumer that ships in this same tree was not moved with it.
`netgen -gui` execs `python/lvs_manager.py`, which does

```python
self.lvsdata = json.load(ifile)
self.toppane.lvsreport.json_repopulate(self.lvsdata)
```

and `python/treeviewsplit.py` began that routine with

```python
ncells = len(lvsdata)
for c in range(0, ncells):
    cellrec = lvsdata[c]          # KeyError: 0 on an object
```

so the GUI of the netgen we ship raised before drawing a single row on the
output of the netgen we ship. Measured in the released image, not inferred.

Every existing JSON test asserted the **content** of the report — our new keys,
read by our own validator. None of them asserted that the shipped **reader**
could still consume it, and a producer test cannot see a broken consumer.

## What this suite gates

Against the `treeviewsplit.py` installed beside the netgen under test (resolved
out of the `netgen` launcher itself, i.e. literally the file `netgen -gui` would
exec), driving the real `TreeViewSplit.json_repopulate` under a real Tk:

| case | container | must |
| --- | --- | --- |
| (a) clean match | object (fork) | render, and the rows must name the compared cell |
| (b) mismatch | object (fork) | render — the failing report is the one a user opens the GUI for |
| (c) upstream | array | still render, so the viewer accepts **both** containers rather than trading one hard-coded shape for another |

Rendering **zero rows** fails in every case: a reader that "handles" the report
by drawing nothing is the same bug, silently.

## Running it

```
make test                                    # or:
NETGEN=/path/to/bin/netgen sh test/run_all.sh
bash test/lvs_json_gui_consumer/run.sh /path/to/bin/netgen
```

Tk needs a display. The suite uses `$DISPLAY` when set and `xvfb-run`
otherwise; with neither it exits 77 after printing a `SKIP:` reason, which
`test/run_all.sh` reports as a named skip — never as a pass.

The fixtures are a two-transistor inverter with generic device model names:
chip- and PDK-agnostic, no foundry tokens.
