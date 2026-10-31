permute default
property default
property parallel none
foreach circuit {-circuit1 -circuit2} {
    foreach dev {rppd sg13_hv_nmos} {
        property "$circuit $dev" tolerance {l 0.01} {w 0.01}
    }
}
