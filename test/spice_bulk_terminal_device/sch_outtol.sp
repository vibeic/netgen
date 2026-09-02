* Schematic side.  The resistor length differs by 15.8% -- outside the 1%
* the deck declares.  This one MUST still fail.
.subckt dut a b sub
Rr1 a b sub resmod w=0.5u l=90u
Cc1 a b sub capmod w=10u l=10u
.ends dut
