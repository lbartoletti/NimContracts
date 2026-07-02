#
# Runtime + structural tests for ghost discipline (Phase N).
#
# Phase N formalises ``ghost var`` / ``ghost proc``: symbols declared in a
# ``ghost:`` block inside a ``contractual`` block may be referenced only from
# contracts (``require:`` / ``ensure:`` / ``cases:`` / ``throw:`` / type
# invariants) and from other ``ghost:`` blocks (a ghost assignment inside the
# body, e.g. ``body: ghost: Gflag = false``). They must NOT be referenced from
# the real body: such a leak compiles in debug (the ghost symbol exists) but
# breaks in release (the ghost declaration compiles away -> "undeclared
# identifier"). The ``contractual`` macro rejects leaks at compile time in debug
# with a clear message naming the symbol, instead of letting it surface as a
# confusing release-only error.
#
# The compile-time rejection is exercised in ``tests/tnegative.nim``; this file
# covers the positive side: ghost symbols ARE usable in contracts and ghost
# blocks, and ghost assignments inside the body are allowed.

import std/unittest
import contracts

# A ghost var declared in the contractual block, before the routines that use
# it, so it is in scope for both ``require:`` (entry) and ``ensure:`` (exit).
contractual:
  ghost:
    var Gflag = true

  proc safeClose() =
    require: Gflag
    ensure: not Gflag
    body:
      ghost:
        Gflag = false
      # real code -- must NOT reference Gflag
      discard

  proc safeOpen() =
    require: not Gflag
    ensure: Gflag
    body:
      ghost:
        Gflag = true
      discard

# A ghost proc (a proof/predicate helper) usable in contracts.
contractual:
  ghost:
    proc ghostPred(n: int): bool = n > 0

  proc checked(n: int): int =
    require: ghostPred(n)
    ensure: result == n
    body:
      n

suite "ghost discipline (Phase N)":
  test "ghost var is usable in require/ensure and mutable via a ghost block":
    check Gflag
    safeClose()
    check not Gflag
    safeOpen()
    check Gflag

  test "ghost proc is callable in a contract":
    check checked(5) == 5

  test "a ghost var may be read in an ensure after mutation via a ghost block":
    contractual:
      ghost:
        var Gstate = 10
      proc setTo(v: int) =
        ensure: Gstate == v
        body:
          ghost:
            Gstate = v
    setTo(42)
    check Gstate == 42
