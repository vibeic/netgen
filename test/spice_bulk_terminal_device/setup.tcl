# A setup deck in the exact spelling foundry netgen decks use: the per-device
# rules are keyed on the DEVICE NAME, so they bind to nothing at all if the
# reader did not name the device correctly.
permute default
property default
property parallel none

set cells1 [cells list -all -circuit1]
set cells2 [cells list -all -circuit2]

foreach dev {resmod capmod} {
    if {[lsearch $cells1 $dev] >= 0} {
	property "-circuit1 $dev" tolerance {l 0.01} {w 0.01}
    }
    if {[lsearch $cells2 $dev] >= 0} {
	property "-circuit2 $dev" tolerance {l 0.01} {w 0.01}
    }
}
