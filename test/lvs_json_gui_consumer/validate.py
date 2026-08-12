#!/usr/bin/env python3
"""Drive netgen's OWN shipped LVS report viewer over a `-json` report.

Usage:
    validate.py [--as-array] <netgen-python-dir> <report.json>

This is not a schema check.  It loads the report exactly the way the netgen
we ship loads it -- `lvs_manager.py` does

    with open(lvspath, 'r') as ifile:
        self.lvsdata = json.load(ifile)
    self.toppane.lvsreport.json_repopulate(self.lvsdata)

-- and calls the real `TreeViewSplit.json_repopulate` from the real
`treeviewsplit.py` installed beside that netgen, under a real Tk.  If the
viewer cannot parse what the producer wrote, this raises where the GUI raises.

`--as-array` feeds the viewer the report's per-cell list on its own, i.e. the
UPSTREAM top-level container, so the same run also proves the viewer did not
merely trade one accepted shape for another.

Output on success:

    ROWS: <n>                 rows the viewer actually inserted
    TEXT: <cell a> | <cell b> | ...   flattened row text (for the caller to grep)

A viewer that "handles" the report by rendering nothing is a failure, not a
pass: ROWS is what the caller asserts on, so an empty tree cannot read as a
success.  Exits non-zero with a diagnosis on any failure.
"""
import json
import sys


def die(msg):
    print("VALIDATE FAIL: " + msg)
    sys.exit(1)


def main(argv):
    args = list(argv)
    as_array = False
    if "--as-array" in args:
        as_array = True
        args.remove("--as-array")
    if len(args) != 2:
        die("usage: validate.py [--as-array] <netgen-python-dir> <report.json>")
    pydir, report = args

    sys.path.insert(0, pydir)
    try:
        import tkinter
    except Exception as exc:                     # pragma: no cover - env issue
        die("tkinter is not importable (%s: %s); the shipped viewer needs it"
            % (type(exc).__name__, exc))
    try:
        from treeviewsplit import TreeViewSplit
    except Exception as exc:
        die("cannot import treeviewsplit from '%s' (%s: %s)"
            % (pydir, type(exc).__name__, exc))

    try:
        with open(report) as ifile:
            lvsdata = json.load(ifile)
    except Exception as exc:
        die("report '%s' is not readable JSON (%s: %s)"
            % (report, type(exc).__name__, exc))

    shape = type(lvsdata).__name__
    if as_array:
        if not isinstance(lvsdata, dict) or not isinstance(
                lvsdata.get("cells"), list):
            die("--as-array needs a report object carrying a 'cells' list; "
                "got a %s" % shape)
        lvsdata = lvsdata["cells"]
        shape = "list (upstream container)"

    try:
        root = tkinter.Tk()
    except Exception as exc:
        die("no usable display for Tk (%s: %s); run under a display or "
            "xvfb-run" % (type(exc).__name__, exc))
    root.withdraw()

    viewer = TreeViewSplit(root)
    viewer.populate("Layout", [], "Schematic", [])

    try:
        viewer.json_repopulate(lvsdata)
    except Exception as exc:
        import traceback
        traceback.print_exc()
        die("json_repopulate() raised %s: %s on a top-level %s -- the viewer "
            "netgen ships cannot read the report netgen writes"
            % (type(exc).__name__, exc, shape))

    rows = []

    def walk(item):
        for child in viewer.treeView.get_children(item):
            values = viewer.treeView.item(child, "values")
            rows.append(" ".join(str(v) for v in values))
            walk(child)

    walk("")
    if not rows:
        die("json_repopulate() rendered ZERO rows from a top-level %s -- a "
            "viewer that silently draws nothing has not read the report"
            % shape)

    print("ROWS: %d" % len(rows))
    print("TEXT: %s" % " | ".join(rows))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
