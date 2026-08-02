#
# Regression tests for type-invariant inheritance.
#
# A subtype ``object of Parent`` inherits the parent's type invariant: the
# effective invariant is the parent's invariant conjoined (AND) with the
# child's own. Routines touching the subtype check the combined invariant.
# A subtype with no own invariant still inherits the parent's invariant.
#
# Nim requires inheritable objects to descend from ``RootObj``. The type, its
# invariant, and the routines that touch it all live in one ``contractual``
# block (a documented limitation, preserved).
#
# Violations raise ``InvariantDefect``. Checks compile away in release.

import std/unittest
import contracts

contractual:
  type Counter = object of RootObj
    x, y: int

  invariant(Counter):
    x > 0 and y > 0

  # Subtype with its OWN invariant: inherits the parent's too.
  type SubCounter = object of Counter
    z: int

  invariant(SubCounter):
    z > 0

  proc newCounter(a, b: int): Counter =
    body:
      Counter(x: a, y: b)

  proc newSub(a, b, c: int): SubCounter =
    ## Constructor. Combined invariant checked at exit on ``result``:
    ## ``(x > 0 and y > 0) and (z > 0)``.
    body:
      SubCounter(x: a, y: b, z: c)

  proc setZ(v: var SubCounter; n: int) =
    ## ``var SubCounter`` -> combined invariant at entry AND exit.
    body:
      v.z = n

  # Subtype with NO own invariant: inherits the parent's invariant only.
  type Sub2 = object of Counter
    z: int

  proc setZ2(v: var Sub2; n: int) =
    ## No own invariant -> inherits ``Counter``'s (x > 0 and y > 0).
    body:
      v.z = n

  # Multi-level inheritance.
  type SubSub = object of SubCounter
    w: int

  invariant(SubSub):
    w > 0

  proc setW(v: var SubSub; n: int) =
    ## Inherits Counter + SubCounter + own -> checks all four fields.
    body:
      v.w = n

  # Parent with NO own invariant, whose field is referenced by the CHILD's
  # own invariant: the parent's fields must still be collected (so
  # ``rewriteFields`` can rewrite them to ``self.<field>``), independently of
  # whether the parent itself declares an invariant.
  type NoInvParent = object of RootObj
    p: int

  type ChildRefsParentField = object of NoInvParent
    q: int

  invariant(ChildRefsParentField):
    p > 0 and q > 0

  proc newChildRefsParentField(pp, qq: int): ChildRefsParentField =
    body:
      ChildRefsParentField(p: pp, q: qq)


suite "subtype with own invariant inherits the parent's invariant":
  test "mutator honoring the combined invariant does not raise":
    var c = newSub(2, 3, 4)
    setZ(c, 9)
    check c.z == 9

  test "mutator violating the child's own invariant raises at exit":
    var c = newSub(2, 3, 4)
    try:
      setZ(c, -1)  # z = -1 violates z > 0
      fail()
    except InvariantDefect:
      discard

  test "mutator violating the inherited invariant raises at entry":
    var c = newSub(2, 3, 4)
    c.x = -1  # break the inherited invariant manually
    try:
      setZ(c, 5)  # entry check sees x = -1
      fail()
    except InvariantDefect:
      discard

  test "constructor returning the subtype checks the combined invariant at exit":
    try:
      discard newSub(0, 5, 5)  # x = 0 violates inherited x > 0
      fail()
    except InvariantDefect:
      discard

  test "constructor violating only the child's own invariant raises at exit":
    try:
      discard newSub(2, 3, -1)  # z = -1 violates z > 0
      fail()
    except InvariantDefect:
      discard


suite "subtype with no own invariant inherits the parent's invariant":
  test "mutator honoring the inherited invariant does not raise":
    var c = newCounter(2, 3)
    var s = Sub2(x: c.x, y: c.y, z: 0)
    setZ2(s, 9)
    check s.z == 9

  test "mutator violating the inherited invariant raises at entry":
    var s = Sub2(x: -1, y: 3, z: 0)  # inherited invariant broken
    try:
      setZ2(s, 9)  # entry check sees x = -1
      fail()
    except InvariantDefect:
      discard


suite "multi-level inheritance accumulates invariants":
  test "mutator honoring all inherited invariants does not raise":
    var c = newSub(2, 3, 4)
    var s = SubSub(x: c.x, y: c.y, z: c.z, w: 7)
    setW(s, 1)
    check s.w == 1

  test "mutator violating the topmost inherited invariant raises at entry":
    var c = newSub(2, 3, 4)
    var s = SubSub(x: c.x, y: c.y, z: c.z, w: 7)
    s.x = -1  # break Counter's invariant
    try:
      setW(s, 1)
      fail()
    except InvariantDefect:
      discard

  test "mutator violating the mid-level inherited invariant raises at entry":
    var c = newSub(2, 3, 4)
    var s = SubSub(x: c.x, y: c.y, z: c.z, w: 7)
    s.z = -1  # break SubCounter's invariant
    try:
      setW(s, 1)
      fail()
    except InvariantDefect:
      discard

  test "mutator violating the own invariant raises at exit":
    var c = newSub(2, 3, 4)
    var s = SubSub(x: c.x, y: c.y, z: c.z, w: 7)
    try:
      setW(s, -1)  # w = -1 violates own w > 0
      fail()
    except InvariantDefect:
      discard


suite "child invariant referencing a field of a parent with no own invariant":
  test "constructor honoring the invariant does not raise":
    let c = newChildRefsParentField(2, 3)
    check c.p == 2
    check c.q == 3

  test "constructor violating the parent-declared field's clause raises at exit":
    try:
      discard newChildRefsParentField(0, 3)  # p = 0 violates p > 0
      fail()
    except InvariantDefect:
      discard