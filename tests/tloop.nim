#
# Regression tests for loop invariants, in particular those referencing
# `` `old `` values. Previously the declarations for the old-value bindings and
# the ``boundedYet`` flag were placed in ``it.pre``; ``handle`` wraps ``it.pre``
# as a precondition condition (``if not (pre): raise``), so applying ``not`` to
# a ``var`` declaration failed to type-check — loop invariants with old values
# could not compile at all. The declarations now live in ``it.head`` (emitted
# before the loop, unwrapped).
#
# Old values rely on ``system.deepCopy``; under Nim 2.x's default ``--mm:orc``
# that needs ``--deepcopy:on`` (the ``nimble tests`` task enables it). On
# ``--mm:refc`` deepCopy is always available.

import std/unittest
import contracts

suite "loop contracts — invariant":
  test "invariant without old values holds":
    var a = 0
    var b = 10
    contractual:
      while a < b:
        invariant:
          b - a >= 0
        body:
          b -= 1
    check a == 0 and b == 0

suite "loop contracts — invariant referencing old values":
  test "range strictly shrinks across iterations":
    var a = 0
    var b = 10
    contractual:
      while a < b:
        invariant:
          (b - a) < `b - a`
        body:
          b -= 1
    check a == 0 and b == 0

  test "invariant referencing old value detects a non-shrinking range":
    var a = 0
    var b = 10
    var iters = 0
    expect(LoopInvariantDefect):
      contractual:
        while a < b and iters < 100:  # bounded fallback: don't hang the
                                       # suite if a regression silences the
                                       # invariant check entirely
          invariant:
            (b - a) < `b - a`
          body:
            inc iters