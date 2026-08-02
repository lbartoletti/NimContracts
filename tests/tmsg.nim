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

  test "require with 'is'/'of' comparisons still compiles (type operand, not bound as a value)":
    type Base = object of RootObj
    type Derived = object of Base
    proc useIs(x: int): int {.contractual.} =
      require:
        x is int
      body:
        x
    proc useOf(b: Base): int {.contractual.} =
      require:
        b of Derived
      body:
        0
    check useIs(3) == 3
    try:
      discard useOf(Base())
      fail()
    except PreConditionDefect:
      discard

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
    var a2 = 0
    var b2 = 4
    try:
      contractual:
        while a2 < b2:
          invariant:
            (b2 - a2) < `b2 - a2`
          body:
            discard
      fail()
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
suite "defect messages show the iteration count for invariants (#14 context)":
  # No DbC language (Eiffel/Ada/D) has a dedicated "context" keyword; the
  # library instruments loop/iterator invariants with an automatic iteration
  # counter shown in the defect message, e.g. ``... (iteration=4)``.

  test "loop invariant failure reports the iteration":
    var i = 0
    try:
      contractual:
        while i < 10:
          invariant:
            i != 3
          body:
            i += 1
      fail()
    except LoopInvariantDefect as e:
      check e.msg.contains("iteration=")
      # The loop invariant is checked at the END of each iteration (after the
      # body), so the counter counts completed bodies: i goes 0->1, 1->2, 2->3
      # (3 bodies), then `i != 3` fails on the 3rd iteration.
      check e.msg.contains("iteration=3")

  test "loop invariant failing on the first iteration reports iteration=1":
    var i = 0
    try:
      contractual:
        while i < 10:
          invariant:
            i > 5
          body:
            i += 1
      fail()
    except LoopInvariantDefect as e:
      check e.msg.contains("iteration=1")

  test "iterator invariant failure reports the yield count":
    iterator bad(n: int): int {.contractual.} =
      invariant:
        yielded != 3
      body:
        for j in 1 .. n:
          yield j
    try:
      for x in bad(5):
        discard x
      fail()
    except LoopInvariantDefect as e:
      # yields 1, 2, 3; the invariant `yielded != 3` fails on the 3rd yield.
      check e.msg.contains("iteration=3")

  test "iteration count is shown alongside operand values":
    var i = 0
    try:
      contractual:
        while i < 10:
          invariant:
            i < 3
          body:
            i += 1
      fail()
    except LoopInvariantDefect as e:
      # Both the operand value and the iteration count should be present.
      check "iteration=" in e.msg
      check "i=3" in e.msg  # i==3 on the 4th iteration (operand value 3)
