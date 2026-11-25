# Observe the actual read and elaboration calls while allowing their stock
# implementation to run. A missing Yosys exercises the documented fallback.
proc assert_equal {id actual expected} {
   if {$actual ne $expected} {error "$id: got {$actual}, expected {$expected}"}
}

proc test_policy {} {
   assert_equal default [netgen::use_yosys] auto
   netgen::use_yosys never
   set netgen::yosys_command __netgen_test_no_such_yosys__
   set existing [netgen::readnet first.v]
   set ::seen {}
   rename netgen::readnet netgen::policy_real_readnet
   proc netgen::readnet {args} {
      lappend ::seen [list read [netgen::use_yosys]]
      tailcall netgen::policy_real_readnet {*}$args
   }
   rename netgen::elaborate netgen::policy_real_elaborate
   proc netgen::elaborate {args} {
      lappend ::seen [list elaborate [netgen::use_yosys]]
      tailcall netgen::policy_real_elaborate {*}$args
   }
   netgen::lvs [list $existing top] {second.v top} {} policy.out -yosys
   assert_equal phases $::seen {{read always} {elaborate never} {elaborate always}}
   assert_equal restored [netgen::use_yosys] never
   rename netgen::readnet {}
   proc netgen::readnet {args} {error "test read failure"}
   assert_equal read_error [catch {netgen::lvs {fresh.v top} {fresh2.v top} {} error.out -yosys} msg] 1
   assert_equal error_message $msg "test read failure"
   assert_equal restored_after_error [netgen::use_yosys] never
}

if {[catch {test_policy} msg opts]} {
   puts stderr [dict get $opts -errorinfo]
   exit 1
}
puts "POLICY PASS"
quit
