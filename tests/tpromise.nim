#
# Regression tests for `promise` used outside a `contractual` block.
#
# `promise` is the one contractual keyword allowed outside `contractual`. It
# expands to a `CustomContractDefect`-raising check when contracts are on (debug)
# and compiles away in release. This file is also the regression test for the
# `CustomContractException` typo (B1): before the fix, `promise` referenced the
# undeclared `CustomContractException` and failed to compile entirely.
#
# `promise` takes a block of conditions (a StmtList), like `require:`/`ensure:`.

import std/[strutils, unittest]
import contracts

suite "promise outside contractual raises CustomContractDefect":
  test "a true condition does not raise":
    promise:
      true
      1 + 1 == 2

  test "a false condition raises CustomContractDefect":
    try:
      promise:
        false
      fail()
    except CustomContractDefect as e:
      check "broke 'false'" in e.msg

  test "the condition source appears in the message":
    var n = 5
    try:
      promise:
        n > 10
      fail()
    except CustomContractDefect as e:
      check "broke 'n > 10'" in e.msg

  test "promise with a comparison reports operand values (Phase F)":
    var n = 5
    try:
      promise:
        n > 10
      fail()
    except CustomContractDefect as e:
      check "n=5" in e.msg
      check "10=10" in e.msg