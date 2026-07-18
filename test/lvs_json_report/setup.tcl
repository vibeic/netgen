# LVS setup for the JSON-report regression.
# Permute commutative device terminals and enable default device properties.
# With default (exact) property comparison, the lay_propbad.spice device-width
# mismatch (W 1u vs 4u) is flagged as a property error -- which the JSON report
# must surface as verdict "mismatch" (property_error_count > 0), never a bare
# "match".
permute default
property default
