#!/usr/bin/env python3
"""Exercise the actual reader, writeback and LVS consumers, not parser mocks."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

HERE = Path(__file__).resolve().parent
binary, dest = sys.argv[1:]
dest = Path(dest)
provider = (HERE / 'provider.sp').read_text()
explicit = (HERE / 'explicit.sp').read_text()
results = {}


def run_reader(name, text, accepted):
    work = dest / name
    work.mkdir()
    source = work / 'input.sp'
    source.write_text(text)
    env = dict(os.environ, INPUT=str(source))
    proc = subprocess.run([binary, '-batch', 'source', str(HERE/'read.tcl')],
                          cwd=work, env=env, capture_output=True, text=True)
    (work/'stdout.log').write_text(proc.stdout)
    (work/'stderr.log').write_text(proc.stderr)
    assert proc.returncode == 0, (name, proc.returncode)
    assert 'RPPD_PORTS 3' in proc.stdout, name
    dump = (work/'dut.spice').read_text()
    # Continuation lines belong to the preceding native writeback device.
    devices = re.findall(r'(?m)^[RXM]\S.*(?:\n[ \t]+.*)*', dump)
    mos = [s for s in devices if 'sg13_hv_nmos:N1' in s]
    assert len(mos) == 1, (name, devices)
    props = re.findall(r'(\S+)=([^\s]+)', mos[0])
    assert len(props) == len(dict(props)), (name, props)
    assert {k.lower(): float(v) for k, v in props} == {
        'ng': 7, 'l': 9.5e-6, 'w': 63e-6, 'm': 1}, (name, props)
    resistor = [s for s in devices if 'rppd:R15' in s]
    if accepted:
        assert 'Badly formed line' not in proc.stderr, (name, proc.stderr)
        assert len(resistor) == 1, (name, devices)
        rprops = re.findall(r'(\S+)=([^\s]+)', resistor[0])
        assert len(rprops) == len(dict(rprops)), (name, rprops)
        assert {k.lower(): float(v) for k, v in rprops} == {
            'value': 5239, 'l': 20e-6, 'w': 1e-6, 'b': 0, 'm': 1}, (name, rprops)
        assert '$SUB' not in dump.upper(), name
        nodes = dict(re.findall(r'(?m)^(\S+)\s+port\s+Net #:\s+(-?\d+)', proc.stdout))
        pins = dict(re.findall(r'(?m)^(rppd:R15/\S+)\s+pin \d+\s+Net #:\s+(-?\d+)', proc.stdout))
        assert list(pins.values()) == [nodes[n] for n in ('net15', 'net16', 'sub!')], (name, pins, nodes)
    else:
        assert 'Badly formed line in input.' in proc.stderr, (name, proc.stderr)
        assert not resistor, (name, devices)
    results[name] = 'PASS'
    print(name + ': PASS', flush=True)


def run_lvs(name, text, match):
    work = dest / name
    work.mkdir()
    (work/'input.sp').write_text(text)
    (work/'reference.sp').write_text(explicit)
    proc = subprocess.run([binary, '-batch', 'lvs', 'input.sp dut',
                           'reference.sp dut', str(HERE/'setup.tcl'), 'result.rpt'],
                          cwd=work, capture_output=True, text=True)
    (work/'stdout.log').write_text(proc.stdout)
    (work/'stderr.log').write_text(proc.stderr)
    assert proc.returncode == 0, (name, proc.returncode)
    report = (work/'result.rpt').read_text()
    assert 'Badly formed line' not in proc.stderr, (name, proc.stderr)
    actual = 'Final result: Circuits match uniquely.' in report
    assert actual == match, (name, actual, report)
    if name == 'WIDTH_OUTSIDE_1PCT':
        assert 'cutoff=1%' in report, (name, report)
    results[name] = 'PASS'
    print(name + ': PASS (' + ('MATCH' if match else 'MISMATCH') + ')', flush=True)


def check(function, name, *args):
    try:
        function(name, *args)
    except (AssertionError, OSError) as error:
        results[name] = 'FAIL: ' + str(error)
        print(name + ': ' + results[name], file=sys.stderr, flush=True)


check(run_reader, 'CDL_BODY_AND_NMOS', provider, True)
check(run_reader, 'EXPLICIT_BODY_AND_NMOS', explicit, True)
check(run_reader, 'CDL_SUB_AFTER_MODEL', provider.replace('$SUB=sub! $[rppd]', '$[rppd] $sub=sub!'), True)
for name, replacement in [
    ('MISSING_BODY', ''), ('EMPTY_BODY', '$SUB='),
    ('DUPLICATE_BODY', '$SUB=sub! $SUB=iovss'),
    ('MALFORMED_BODY', '$SUB=sub!=iovss'), ('BARE_SUB', '$SUB'),
]:
    check(run_reader, name, provider.replace('$SUB=sub!', replacement), False)
check(run_reader, 'MISSING_MODEL', provider.replace('$[rppd]', ''), False)
check(run_lvs, 'CDL_EQUIVALENT', provider, True)
check(run_lvs, 'BODY_MOVED', provider.replace('$SUB=sub!', '$SUB=iovss'), False)
check(run_lvs, 'WIDTH_INSIDE_1PCT', provider.replace('w=63.000u', 'w=63.4u'), True)
check(run_lvs, 'WIDTH_OUTSIDE_1PCT', provider.replace('w=63.000u', 'w=64.26u'), False)
(dest/'RESULTS.json').write_text(json.dumps(results, indent=2)+'\n')
if any(value != 'PASS' for value in results.values()):
    raise SystemExit(1)
print('PASS: CDL body connectivity, reader error isolation, and strict native LVS controls')
