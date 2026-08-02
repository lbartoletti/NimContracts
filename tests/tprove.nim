#
# Runtime tests for the const-fold proof mode, default (prove OFF).
#
# The const-fold proof mode adds a "poor man's proof" gated by
# ``-d:contractsProve``: when on, a contract condition that Nim can
# constant-fold is checked at compile time --
# provably true -> dropped (no runtime check), provably false -> compile error.
# Non-constant conditions fall back to the runtime check. This file runs under
# the default (prove OFF) path exercised by ``nimble test``: constant
# conditions are still checked at runtime like any other, so a provably-false
# constant ``require`` raises ``PreConditionDefect`` at runtime rather than
# being a compile error. The prove-ON behaviour (compile error / dropped) is
# pinned in ``tests/tnegative.nim`` (compiled with ``-d:contractsProve``).

import std/unittest
import contracts

const lo = 0
const hi = 100

suite "const-fold proof OFF (runtime checks, no -d:contractsProve)":
  test "a constant-true require passes at runtime":
    proc p(x: int): int {.contractual.} =
      require: lo <= hi
      body: x
    check p(5) == 5

  test "a constant-false require raises at runtime (no prove mode)":
    proc p(x: int): int {.contractual.} =
      require: lo > hi
      body: x
    try:
      discard p(5)
      fail()
    except PreConditionDefect:
      discard

  test "a constant-true ensure passes at runtime":
    proc p(x: int): int {.contractual.} =
      ensure: lo <= hi
      body: x
    check p(5) == 5

  test "a non-constant require checks at runtime":
    proc p(x: int): int {.contractual.} =
      require: x >= 0
      body: x
    check p(5) == 5
    try:
      discard p(-1)
      fail()
    except PreConditionDefect:
      discard