The public IHP SG13G2 provider CDL contains:

```
RR15 net15 net16 5.239K $SUB=sub! $[rppd] l=20u w=1u b=0 m=1
MN1 iovss in iovss sub! sg13_hv_nmos m=1 w=63.000u l=9.5u ng=7
```

The model `libs.tech/ngspice/models/resistors_mod.lib` declares
`.subckt rppd 1 2 bn`. The provider's KLayout
`libs.tech/klayout/tech/lvs/rule_decks/custom_reader.lvs` also interprets
`$SUB=` as this third terminal. Source: https://github.com/IHP-GmbH/IHP-Open-PDK
(provider CDL SHA256 `7a30e902099e8a8f85e0ae853167904df3793357a793a7b4dc82237b72b3eec4`).

`provider.sp` retains the exact resistor record and following NMOS record.
The native three-terminal `xr_bias` record first admits the same model through
the existing X-device reader, as in the original extracted consumer. There
is no invented empty subcircuit or model. `explicit.sp` expresses the same
resistor using the already-supported positional body syntax.

The test inspects native reader contents and SPICE writeback, then performs
LVS against that explicit-body reference. Missing, empty, repeated, malformed,
and model-less `$SUB` forms must be diagnosed and refused, while the following
NMOS remains intact and free of rejected resistor properties. A moved body
and a width outside the unchanged 1% tolerance must still mismatch. A width
inside 1% must match. Raw process output, writeback, reports, and case IDs can
be retained with `NETGEN_TEST_EVIDENCE_DIR`.
