* Schematic side, geometry identical to the layout.  Used by the body-terminal
* negative, so that the ONLY thing that can differ is the third terminal.
.subckt dut a b sub
Rr1 a b sub resmod w=0.5u l=76.8u
Cc1 a b sub capmod w=10u l=10u
.ends dut
