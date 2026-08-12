#!/bin/sh
#
# Run every regression suite under test/*/ and report a real number.
#
# WHY THIS FILE EXISTS
# --------------------
# Before it, `make test` in this tree printed
#
#     make: Nothing to be done for 'test'.
#
# and exited 0.  There is no `test` target in the Makefile, and `test` is a
# DIRECTORY, so make considered the goal already satisfied and ran nothing.
# Fourteen suites -- ~1,300 lines of FAIL->PASS proof for the LVS-fidelity
# fixes this fork carries -- were executed by nothing at all, while the most
# obvious CI step anyone would write (`make test`) went green.  That is worse
# than having no tests: it is a green light with nothing behind it, and the
# fixes those suites guard could regress with nothing to notice.
#
# WHAT IT GUARANTEES
# ------------------
#   * Every test/*/run.sh is INVOKED.  Not named, not collected -- invoked.
#   * An empty glob is a FAILURE.  "No suites found" can never read as a pass;
#     that is the same defect in a new costume (`pytest` exits 0 when it
#     collects nothing, and so would a naive `for f in ...; do ...; done`).
#   * Zero suites EXECUTED is a FAILURE, even if every one of them was skipped
#     for an honest environmental reason.  A run that measured nothing did not
#     pass.
#   * A suite that exits 0 without printing its own `PASS:` line is a FAILURE.
#     Every suite here ends with one; an exit-0 with no verdict means the body
#     was short-circuited (a `set -e` abort in a subshell, a fixture that never
#     arrived), which is precisely the shape this runner exists to catch.
#   * A skip is NAMED and printed.  A silent skip is indistinguishable from a
#     pass, so there are none.  A suite can skip ITSELF for a dependency only
#     it knows about by exiting 77 after printing a "SKIP:" reason -- exit 77
#     with no reason given is a FAILURE, not a skip.
#   * Every test/*/validate.py -- the python validators the suites drive for
#     their JSON assertions -- is parsed up front, so a broken validator is one
#     clear message rather than several suites failing as if netgen were at
#     fault.
#   * The exit status is non-zero if any suite failed.
#
# THE NETGEN UNDER TEST
# ---------------------
# There is no runnable netgen in the build tree: `make` produces tclnetgen.so
# and tcltk/netgenexec, and bin/netgen is a wrapper script that configure
# generates with the INSTALL prefix baked in.  So the suites must run against
# an INSTALLED netgen.  Resolution order, first hit wins:
#
#     $NETGEN                       (what `make test` passes: $(DESTDIR)$(INSTALL_BINDIR)/netgen)
#     $DESTDIR$INSTALL_BINDIR/netgen
#     netgen on $PATH
#
# If none of those is executable the run ERRORS (exit 2) and says which paths
# it tried.  "The tool under test is absent" is never a pass.
#
# Usage:   sh test/run_all.sh [NETGEN_BIN]
#          make test                       (the intended entry point)
#          NETGEN=/foss/tools/netgen/bin/netgen sh test/run_all.sh
#
# Env:     NETGEN                 netgen to test
#          PYTHON                 python interpreter for the suites that use one
#                                 (default python3)
#          NETGEN_TEST_TIMEOUT    per-suite wall clock, seconds (default 600;
#                                 0 disables).  Honoured only if timeout(1)
#                                 exists.
#          NETGEN_TEST_SHELL      shell used to run each suite (default bash;
#                                 the suites use bash-only syntax such as
#                                 "${@:3}" and MUST NOT be run under dash).
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"

# ---------------------------------------------------------------------------
# Resolve the netgen under test.
# ---------------------------------------------------------------------------
NETGEN_BIN="${1:-${NETGEN:-}}"
tried=""

try_bin() {
   [ -n "${1:-}" ] || return 1
   tried="$tried
      $1"
   [ -x "$1" ] || return 1
   NETGEN_BIN="$1"
   return 0
}

if [ -z "$NETGEN_BIN" ] || [ ! -x "$NETGEN_BIN" ]; then
   want="$NETGEN_BIN"
   NETGEN_BIN=""
   try_bin "$want" \
      || try_bin "${DESTDIR:-}${INSTALL_BINDIR:-}/netgen" \
      || try_bin "$(command -v netgen 2>/dev/null || true)" \
      || {
         echo "ERROR: no runnable netgen found.  Tried:$tried"
         echo "       netgen must be INSTALLED before the suites can run --"
         echo "       the build tree contains no runnable binary."
         echo "       ./configure --prefix=<p> && make && make install,"
         echo "       then: make test   (or NETGEN=<p>/bin/netgen sh test/run_all.sh)"
         exit 2
      }
fi

# ---------------------------------------------------------------------------
# The shell the suites need.  They declare #!/bin/bash and use bash-only
# syntax; running them under dash fails with "Bad substitution" -- measured on
# test/liberty_pgpin_globals/run.sh, which dies at "${@:3}".  Invoking them
# through an explicit interpreter also means a suite whose executable bit was
# lost in a merge still runs (test/connectivity_global_match/run.sh was mode
# 0644 and returned 126 when executed directly).
# ---------------------------------------------------------------------------
TEST_SHELL="${NETGEN_TEST_SHELL:-bash}"
if ! command -v "$TEST_SHELL" >/dev/null 2>&1; then
   echo "ERROR: '$TEST_SHELL' not found; the suites require bash-only syntax."
   echo "       Install bash, or set NETGEN_TEST_SHELL to a bash-compatible shell."
   exit 2
fi

PYTHON="${PYTHON:-python3}"
have_python=1
command -v "$PYTHON" >/dev/null 2>&1 || have_python=0

TIMEOUT="${NETGEN_TEST_TIMEOUT:-600}"
timeout_prefix=""
if [ "$TIMEOUT" != "0" ] && command -v timeout >/dev/null 2>&1; then
   timeout_prefix="timeout $TIMEOUT"
fi

echo "netgen regression suites"
echo "  netgen  : $NETGEN_BIN"
echo "  shell   : $TEST_SHELL"
echo "  python  : $PYTHON$([ "$have_python" = 1 ] || echo '   (ABSENT)')"
echo "  timeout : ${timeout_prefix:-none}"
echo

# ---------------------------------------------------------------------------
# Collect the suites.  An empty glob is a failure, not an empty success.
# ---------------------------------------------------------------------------
suites=""
n_found=0
for run in "$HERE"/*/run.sh; do
   [ -f "$run" ] || continue
   suites="$suites $run"
   n_found=$((n_found + 1))
done

if [ "$n_found" -eq 0 ]; then
   echo "FAIL: no test suites found under $HERE/*/run.sh"
   echo "      An empty suite list is a failure, never a pass -- if the tests"
   echo "      moved, this runner is stale and is reporting on nothing."
   exit 1
fi

# ---------------------------------------------------------------------------
# Pre-flight: the suites drive python validators (test/*/validate.py) for their
# JSON assertions.  Parse them all up front, so a syntax error in one validator
# surfaces as ONE clear message here instead of as a handful of suites failing
# for reasons that look like netgen's fault.
# ---------------------------------------------------------------------------
if [ "$have_python" = 1 ]; then
   validators=""
   for v in "$HERE"/*/validate.py; do
      [ -f "$v" ] || continue
      validators="$validators $v"
   done
   if [ -n "$validators" ]; then
      # ast.parse only -- no bytecode is written beside the sources.
      if ! "$PYTHON" -c 'import ast,sys
for p in sys.argv[1:]:
    with open(p) as fh:
        ast.parse(fh.read(), p)
' $validators; then
         echo "FAIL: a test validator (test/*/validate.py) does not parse; the"
         echo "      suites that depend on it cannot be trusted.  Fix it first."
         exit 1
      fi
   fi
fi

n_pass=0
n_fail=0
n_skip=0
failed=""
skipped=""

for run in $suites; do
   name="$(basename "$(dirname "$run")")"

   # A NAMED skip, for a dependency this host does not have.  Detected from the
   # suite itself rather than a hand-kept list, so a new suite that uses python
   # is covered the day it lands.
   if [ "$have_python" = 0 ] && grep -q 'PYTHON' "$run"; then
      echo "SKIP $name -- needs '$PYTHON' (not on this host); the suite drives"
      echo "     a python validator for its JSON assertions."
      n_skip=$((n_skip + 1))
      skipped="$skipped $name(no-python)"
      continue
   fi

   out="$($timeout_prefix "$TEST_SHELL" "$run" "$NETGEN_BIN" 2>&1)"
   rc=$?                      # captured BEFORE anything else touches $?

   # A suite may skip ITSELF for a dependency only it knows about (a display
   # for the Tk viewer, for instance) by exiting 77 -- the autotools skip
   # code -- AFTER printing a "SKIP:" line saying why.  The reason is
   # mandatory: an exit 77 with nothing said is an unexplained non-run, and is
   # reported as a failure.  A skip still never counts as a pass; the
   # everything-was-skipped check below stands.
   if [ "$rc" -eq 77 ] && printf '%s\n' "$out" | grep -q '^SKIP:'; then
      echo "SKIP $name -- $(printf '%s\n' "$out" | sed -n 's/^SKIP: *//p' | head -1)"
      printf '%s\n' "$out" | sed 's/^/     | /'
      n_skip=$((n_skip + 1))
      skipped="$skipped $name(self)"
      continue
   fi

   if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q '^PASS:'; then
      echo "PASS $name"
      n_pass=$((n_pass + 1))
   else
      if [ "$rc" -eq 0 ]; then
         why="exited 0 but printed no 'PASS:' verdict -- the body did not run to its end"
      elif [ "$rc" -eq 124 ]; then
         why="TIMED OUT after ${TIMEOUT}s"
      else
         why="exit $rc"
      fi
      echo "FAIL $name ($why)"
      printf '%s\n' "$out" | sed 's/^/     | /'
      n_fail=$((n_fail + 1))
      failed="$failed $name"
   fi
done

echo
echo "-------------------------------------------------------------"
echo "suites: $n_found found, $n_pass passed, $n_fail failed, $n_skip skipped"
[ -n "$failed" ]  && echo "failed:$failed"
[ -n "$skipped" ] && echo "skipped:$skipped"
echo "-------------------------------------------------------------"

# Everything skipped is not a pass: the run measured nothing.
if [ "$((n_pass + n_fail))" -eq 0 ]; then
   echo "FAIL: no suite actually EXECUTED ($n_skip skipped)."
   echo "      A run that measured nothing does not pass."
   exit 1
fi

[ "$n_fail" -eq 0 ] || exit 1
exit 0
