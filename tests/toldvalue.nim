#
# Regression tests for the "old values" feature in postconditions (`` `old ``).
# Previously the old value was declared (``var `x`: type(x)``) but never
# assigned, so postconditions referencing it saw the zero/default value and
# broke even for correct routines. Affects every memory manager.
#
# Note: under Nim 2.x's default ``--mm:orc`` the old-value mechanism uses
# ``system.deepCopy``, which requires ``--deepcopy:on`` to compile. The
# ``nimble tests`` task enables it; on ``--mm:refc`` deepCopy is always
# available.

import unittest
import contracts

suite "old values in postconditions":
  test "old value of a value parameter is captured before the body runs":
    proc inc(x: int): int {.contractual.} =
      ensure:
        result == `x` + 1
      body:
        x + 1
    check inc(5) == 6
    check inc(-3) == -2

  test "old value works for sequence length":
    proc append(s: seq[int]; v: int): seq[int] {.contractual.} =
      ensure:
        result.len == `s`.len + 1
      body:
        s & @[v]
    check append(@[1, 2, 3], 4).len == 4

  test "postcondition using old value detects a wrong result":
    proc badInc(x: int): int {.contractual.} =
      ensure:
        result == `x` + 1
      body:
        x  # bug: returns x instead of x + 1
    expect PostConditionDefect:
      discard badInc(5)