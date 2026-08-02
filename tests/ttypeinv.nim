#
# Regression tests for type invariants.
#
# A type declares an invariant over its fields via a top-level
# ``invariant(T): <expr over fields>`` call in a ``contractual`` block. The
# invariant is checked automatically on routines of the SAME block whose
# signature touches ``T``:
#   - ``var T`` parameter  -> check at entry AND at exit (defer)
#   - ``T`` value parameter -> check at entry only
#   - return type ``T``    -> check at exit (defer) on ``result`` (constructors)
#
# Violations raise ``InvariantDefect``. Checks compile away in release mode.
#
# Out of scope (documented): inheritance rules, exception contracts, type
# aliases/generics (matching is by name), invariants declared in a block
# separate from the type definition.

import std/[strutils, unittest]
import contracts

# Everything (the type, its invariant, and the routines that touch it) lives in
# a single ``contractual`` block: the macro pre-scans the block to build the
# type->invariant map, then injects checks into the routines.
contractual:
  type Counter = object
    x, y: int

  invariant(Counter):
    x > 0 and y > 0

  proc newCounter(a, b: int): Counter =
    ## Constructor. The invariant is checked at exit on ``result``.
    ensure:
      result.x == a and result.y == b
    body:
      Counter(x: a, y: b)

  proc setX(v: var Counter; n: int) =
    ## Mutator. ``var Counter`` -> invariant checked at entry AND at exit.
    require:
      n > 0
    body:
      v.x = n

  proc setXBad(v: var Counter; n: int) =
    ## Mutator that can violate the invariant at exit.
    body:
      v.x = n  # caller may pass n <= 0 -> invariant violated at exit

  proc readX(c: Counter): int =
    ## Value parameter -> invariant checked at entry only.
    ensure:
      result == c.x
    body:
      c.x

  func constCounter(a: int): Counter =
    ## ``func`` returning ``Counter`` (no side effects) -> invariant at exit.
    body:
      Counter(x: a, y: a)

  proc sumWithLog(c: Counter; log: seq[int]): int =
    ## A non-ident parameter type (``seq[int]``) alongside a type-invariant
    ## parameter must not crash the invariant scan (it can never match a
    ## plain-object invariant, so it is simply skipped).
    ensure:
      result == c.x + c.y
    body:
      c.x + c.y


suite "type invariant is checked on construction (return T)":
  test "constructor honoring the invariant does not raise":
    let c = newCounter(3, 5)
    check c.x == 3
    check c.y == 5

  test "constructor violating the invariant raises InvariantDefect at exit":
    try:
      discard newCounter(0, 5)  # x = 0 violates x > 0
      fail()
    except InvariantDefect as e:
      check "broke '" in e.msg

  test "func returning T honors the invariant":
    let c = constCounter(7)
    check c.x == 7 and c.y == 7

  test "func returning T violating the invariant raises at exit":
    try:
      discard constCounter(0)
      fail()
    except InvariantDefect:
      discard

suite "type invariant is checked on mutators (var T)":
  test "mutator honoring the invariant does not raise":
    var c = newCounter(2, 2)
    setX(c, 9)
    check c.x == 9

  test "mutator violating the invariant at exit raises InvariantDefect":
    var c = newCounter(2, 2)
    try:
      setXBad(c, -1)  # sets x = -1 -> invariant violated at exit
      fail()
    except InvariantDefect:
      discard

  test "mutator receiving an already-violating instance raises at entry":
    var c = newCounter(2, 2)
    c.x = -1  # break the invariant manually, bypassing contracts
    try:
      setX(c, 4)  # entry check on v sees x = -1
      fail()
    except InvariantDefect:
      discard

suite "type invariant is checked on value parameters (T)":
  test "value parameter honoring the invariant does not raise":
    let c = newCounter(4, 4)
    check readX(c) == 4

  test "value parameter violating the invariant raises at entry":
    var c = newCounter(4, 4)
    c.y = 0  # break manually
    try:
      discard readX(c)  # entry check on c sees y = 0
      fail()
    except InvariantDefect:
      discard

  test "a seq[int] parameter alongside a type-invariant parameter does not crash the scan":
    let c = newCounter(4, 4)
    check sumWithLog(c, @[1, 2, 3]) == 8

suite "type invariant on a variant object (case fields)":
  contractual:
    type Shape = object
      case isCircle: bool
      of true:
        r: float
      of false:
        s: float

    invariant(Shape):
      (if isCircle: r > 0 else: s > 0)

    proc mkCircle(rr: float): Shape =
      body:
        Shape(isCircle: true, r: rr)

  test "invariant referencing a case-branch field does not crash and holds":
    check mkCircle(2.0).r == 2.0

  test "invariant referencing a case-branch field raises on violation":
    try:
      discard mkCircle(-1.0)
      fail()
    except InvariantDefect:
      discard

suite "type invariant body using object-constructor / named-arg syntax":
  contractual:
    type Box = object
      x: int

    invariant(Box):
      x > 0 and Box(x: x).x > 0

    proc mkBox(a: int): Box =
      body:
        Box(x: a)

  test "a constructor field label matching a field name is not rewritten":
    check mkBox(3).x == 3