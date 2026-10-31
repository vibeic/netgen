if {[catch {
    netgen::readnet spice $::env(INPUT) 1
    puts "RPPD_PORTS [netgen::ports {rppd 1}]"
    netgen::contents {dut 1}
    # Use a fresh format object: Tcl caches table indices, and the readnet
    # and writenet C commands use different format tables on their stacks.
    netgen::writenet [string tolower SPICE] dut 1
} message]} {
    puts stderr $message
    exit 1
}
exit 0
