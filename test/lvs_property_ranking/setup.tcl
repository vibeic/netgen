# LVS setup for the property-mismatch ranking (D5) regression.
# Permute commutative device terminals and use default (exact) property
# comparison so every out-of-spec transistor width is flagged as a property
# error -- the ranked list must then order them by |delta| magnitude.
permute default
property default
