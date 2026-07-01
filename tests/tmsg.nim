#
# Regression tests for issue #14: defect messages should show the runtime
# values of the operands of a violated comparison, not just the source text.
# A violated ``result == `x` + 1`` should report e.g.
# ``broke 'result == `x` + 1' ... [result=5, `x` + 1=6]``.
#
# Types without a ``$`` must not break the contract: their operand shows
# ``<no $>`` instead of failing to compile.
#
# ``and``/``or`` and non-comparison clauses fall back to the bare message
# (which side of an ``and`` failed is ambiguous, so values are not shown).

import std/[strutils, unittest]
import contracts

suite "defect messages show runtime values (#14)":
  test "postcondition shows both operands' values":
    proc badInc(x: int): int {.contractual.} =
      ensure:
        result == `x` + 1
      body:
        x  # bug: returns x instead of x + 1
    try:
      discard badInc(42)
      fail()  # should have raised
    except PostConditionDefect as e:
      check e.msg.contains("broke '")          # base message kept
      check e.msg.contains("result")           # lhs operand named
      check e.msg.contains("`x` + 1")          # rhs operand named (old value)
      check e.msg.contains("=42")              # lhs runtime value (result)
      check e.msg.contains("=43")              # rhs runtime value (`x` + 1)

  test "precondition shows both operands' values":
    proc sqrt(x: int): int {.contractual.} =
      require:
        x >= 0
      body:
        0
    try:
      discard sqrt(-7)
      fail()
    except PreConditionDefect as e:
      check e.msg.contains("x")
      check e.msg.contains("=-7")

  test "loop invariant shows the shrinking operands":
    var a = 0
    var b = 4
    expect LoopInvariantDefect:
      contractual:
        while a < b:
          invariant:
            (b - a) < `b - a`
          body:
            discard  # does not shrink -> violates strict-shrink on 2nd iter
    # The message is produced; check it carries the operands when captured.
    var a2 = 0
    var b2 = 4
    try:
      contractual:
        while a2 < b2:
          invariant:
            (b2 - a2) < `b2 - a2`
          body:
            discard
    except LoopInvariantDefect as e:
      check e.msg.contains("b2 - a2")
      check e.msg.contains("=4")  # both operands are 4 on the failing iter

  test "operand without $ does not break compilation":
    type NoDollar = distinct int
    proc `==`(a, b: NoDollar): bool {.borrow.}  # has ==, but no `$`
    # The contract must still compile and the message must show "<no $>"
    # rather than failing to compile.
    proc badFirst(n: NoDollar): NoDollar {.contractual.} =
      ensure:
        result == n
      body:
        NoDollar(2)  # wrong: returns 2, n is 1 -> violates result == n
    try:
      discard badFirst(NoDollar(1))
      fail()
    except PostConditionDefect as e:
      check e.msg.contains("<no $>")

  test "non-comparison clause still raises with the bare message":
    var flag = false
    expect PreConditionDefect:
      try:
        proc p(x: int): int {.contractual.} =
          require:
            x > 0 and x < 10   # `and` -> no per-operand values, but still raises
          body:
            x
        discard p(50)
      except PreConditionDefect as e:
        check "broke '" in e.msg
        raise