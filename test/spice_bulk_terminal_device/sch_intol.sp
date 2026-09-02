* Schematic side.  The resistor length differs from the layout's by
* 0.00638% -- far inside the 1% the setup deck declares for this device.
.subckt dut a b sub
Rr1 a b sub resmod w=0.5u l=76.8049u
Cc1 a b sub capmod w=10u l=10u
.ends dut
