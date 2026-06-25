import math
import unittest
import contracts

# Regression test: `func` (nnkFuncDef) was not handled by the `contractual`
# macro — only `proc`/`converter`/`method` were. A generic, inline `func`
# with require/ensure must now transform, check in debug, and compile away
# in release (release is exercised by `nimble testRelease`).

func fastTwoSum[T: SomeFloat](a, b: T): (T, T) {.contractual, inline.} =
  ## Returns (s, e) with a + b = s + e exactly. Precondition: |a| >= |b|.
  require:
    abs(a) >= abs(b)
  ensure:
    result[0] + result[1] == a + b
  body:
    result[0] = a + b
    result[1] = b - (result[0] - a)

func square[T: SomeFloat](x: T): T {.contractual.} =
  ensure:
    result >= T(0)
  body:
    x * x


suite "func (nnkFuncDef) contracts":
  test "generic inline func honours postcondition":
    let (s, e) = fastTwoSum(10.0, 1.0)
    check s == 11.0
    check e == 0.0
    check s + e == 11.0

  test "generic inline func works for float32":
    let (s, e) = fastTwoSum(5.0'f32, 1.0'f32)
    check s == 6.0'f32
    check e == 0.0'f32

  test "precondition violation raises in debug":
    expect(PreConditionDefect):
      discard fastTwoSum(1.0, 10.0) # |a| < |b|: violates require

  test "non-generic func with postcondition":
    check square(3.0) == 9.0
    check square(-2.0'f32) == 4.0'f32