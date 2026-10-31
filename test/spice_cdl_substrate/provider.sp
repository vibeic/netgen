* Exact native Xr_bias model admission from retained ldo.sp
.subckt ldo vin nbias vss
xr_bias vin nbias vss rppd w=0.5u l=90u
.ends ldo
.subckt dut net15 net16 sub! iovss in
RR15 net15 net16 5.239K $SUB=sub! $[rppd] l=20u w=1u b=0 m=1 
MN1 iovss in iovss sub! sg13_hv_nmos m=1 w=63.000u l=9.5u ng=7
.ends dut
