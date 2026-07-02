#
# Runtime tests for contract cases ``cases:`` (Phase L, SPARK ``Contract_Cases``).
#
# A ``cases:`` clause declares a set of ``(guard) => ensure: <cond>`` cases: a
# postcondition that branches on the case guards. SPARK proves disjointness and
# completeness statically; NimContracts checks at runtime that exactly one guard
# holds, and that the matching case's ``ensure`` is satisfied. If zero or more
# than one guard holds, ``ContractCaseDefect`` is raised; if the matching case's
# ``ensure`` fails, ``PostConditionDefect`` is raised (it is a postcondition).
#
# Guards and ensures may reference ``old`` values, ``result`` and parameters
# (evaluated at exit, deferred like a plain ``ensure:``). Checks compile away in
# release mode (release behavior is verified separately).

import std/[strutils, unittest]
import contracts

suite "cases: contract cases (runtime)":
  test "the matching case's ensure holds -> no raise":
    proc p(x: int): int {.contractual.} =
      require:
        x >= 0
      cases:
        (x == 0):
          ensure: result == 0
        (x > 0):
          ensure: result == x - 1
      body:
        result = if x == 0: 0 else: x - 1
    check p(0) == 0
    check p(5) == 4

  test "the matching case's ensure failing -> PostConditionDefect":
    proc p(x: int): int {.contractual.} =
      cases:
        (x == 0):
          ensure: result == 0
        (x > 0):
          ensure: result == x - 1
      body:
        result = if x == 0: 0 else: x # wrong: should be x - 1
    check p(0) == 0
    try:
      discard p(5)
      fail()
    except PostConditionDefect as e:
      check "x - 1" in e.msg

  test "no guard matching -> ContractCaseDefect (completeness)":
    proc p(x: int): int {.contractual.} =
      cases:
        (x == 0):
          ensure: result == 0
        (x == 1):
          ensure: result == 1
      body:
        x
    try:
      discard p(5) # neither guard holds
      fail()
    except ContractCaseDefect as e:
      check "contract cases" in e.msg

  test "overlapping guards -> ContractCaseDefect (disjointness)":
    proc p(x: int): int {.contractual.} =
      cases:
        (x > 0):
          ensure: result == x
        (x > 10): # overlaps with x > 0 when x > 10
          ensure: result == x
      body:
        x
    check p(5) == 5 # only the first guard holds
    try:
      discard p(20) # both guards hold
      fail()
    except ContractCaseDefect:
      discard

  test "old values may appear in a case ensure":
    proc p(x: int): int {.contractual.} =
      cases:
        (x > 0):
          ensure: result == `x` + 1
      body:
        x + 1
    check p(5) == 6

  test "cases coexist with a plain ensure (both checked at exit)":
    proc p(x: int): int {.contractual.} =
      ensure:
        result >= 0
      cases:
        (x > 0):
          ensure: result == x
      body:
        x
    # both the plain ensure (result >= 0) and the case ensure (result == x) hold
    check p(7) == 7
    # the plain ensure holds (0 >= 0) but no case guard matches -> the cases
    # check still fires (ContractCaseDefect), proving both run at exit
    try:
      discard p(0)
      fail()
    except ContractCaseDefect:
      discard
