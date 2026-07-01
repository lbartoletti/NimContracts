#
# Regression tests for Phase I (Part B): exception contracts.
#
# ``throw(E): cond`` declares that if exception ``E`` escapes the routine, ``cond``
# must hold; otherwise ``ExceptionContractDefect`` is raised (and ``E`` is swallowed).
# If ``cond`` holds, ``E`` is re-raised as-is. Implemented by wrapping the body in a
# ``try/except``. Checks compile away in release mode (the tests below run in debug,
# where checks are active; release behavior is verified separately).
#
# ``throw`` is supported on proc/func/method/converter. ``cond`` is evaluated at the
# point ``E`` is caught (params/locals/``result`` in scope). ``old`` is not supported
# in ``throw`` conditions (v1 limitation, documented).

import std/[strutils, unittest]
import contracts

# A routine that always raises ValueError; whether it is a contract violation depends
# on the ``throw`` condition (here a plain bool parameter).
proc risky(flag: bool): int {.contractual.} =
  throw(ValueError):
    flag
  body:
    raise newException(ValueError, "always")


suite "throw(E): cond gates whether E may escape":
  test "cond true -> E is re-raised as-is":
    try:
      discard risky(true)
      fail()
    except ValueError:
      discard  # good: ValueError escaped (cond held)

  test "cond false -> ExceptionContractDefect replaces E":
    try:
      discard risky(false)
      fail()
    except ExceptionContractDefect as e:
      check "broke '" in e.msg
      check "on throw of ValueError" in e.msg
    except ValueError:
      fail()  # ValueError should have been replaced by the defect

  test "an ensure clause does not mask the original exception when the body raises before assigning result":
    proc riskyWithEnsure(flag: bool): int {.contractual.} =
      ensure:
        result > 0
      throw(ValueError):
        flag
      body:
        raise newException(ValueError, "boom before result is set")
    try:
      discard riskyWithEnsure(true)
      fail()
    except ValueError as e:
      check e.msg == "boom before result is set"  # not a PostConditionDefect
    except PostConditionDefect:
      fail()  # the deferred ensure check must be skipped while unwinding


suite "throw condition is evaluated at raise time":
  test "cond sees the mutated state of a var parameter":
    proc mutateAndThrow(v: var int): int {.contractual.} =
      throw(ValueError):
        v > 0
      body:
        v = -5
        raise newException(ValueError, "x")
    var n = 3
    try:
      discard mutateAndThrow(n)
      fail()
    except ExceptionContractDefect:
      discard  # v is now -5 (mutated), so `v > 0` is false -> defect
    check n == -5


suite "multiple throw clauses give one except branch per exception":
  # NOTE: branch order matters the same way as a hand-written ``try/except`` --
  # an exception is caught by the first branch whose type is an ancestor.
  # ``KeyError`` is a subtype of ``ValueError`` in Nim, so a ``throw(ValueError)``
  # clause would also gate a ``KeyError``; this test uses ``OSError`` (a sibling
  # of ``ValueError``) to keep the two branches independent.
  proc multi(kind: int): int {.contractual.} =
    throw(ValueError):
      kind == 1
    throw(OSError):
      kind == 2
    body:
      if kind in {1, 3}: raise newException(ValueError, "v")
      if kind == 2: raise newException(OSError, "o")
      0

  test "ValueError with cond true is re-raised":
    try:
      discard multi(1)
      fail()
    except ValueError:
      discard

  test "ValueError with cond false is replaced by the defect":
    try:
      discard multi(3)  # ValueError raised, but kind==1 is false
      fail()
    except ExceptionContractDefect:
      discard

  test "OSError with cond true is re-raised":
    try:
      discard multi(2)
      fail()
    except OSError:
      discard

  test "an exception with no matching throw clause propagates untouched":
    proc other(kind: int): int {.contractual.} =
      throw(ValueError):
        kind == 1
      body:
        # OSError is a sibling of ValueError (not a subtype), so it is NOT
        # caught by the ``throw(ValueError)`` branch and propagates as-is.
        if kind == 9: raise newException(OSError, "o")
        0
    try:
      discard other(9)
      fail()
    except OSError:
      discard  # no throw(OSError) clause -> propagates as-is


suite "throw condition message shows operand values (Phase F)":
  test "comparison cond reports its operands":
    proc lenIs3(s: string): int {.contractual.} =
      throw(ValueError):
        s.len == 3
      body:
        raise newException(ValueError, "x")
    try:
      discard lenIs3("ab")  # s.len == 2, cond `s.len == 3` false
      fail()
    except ExceptionContractDefect as e:
      check "s.len == 3" in e.msg
      check "on throw of ValueError" in e.msg
      check "=2" in e.msg  # lhs runtime value (s.len)
      check "=3" in e.msg  # rhs runtime value (3)


# ``method`` must be declared at top level (Nim forbids it inside templates like
# ``test``), and it needs an object-typed receiver for dispatch.
type Greeter = object of RootObj
  name: string

method speak(g: Greeter): string {.base, contractual.} =
  throw(ValueError):
    g.name.len > 0
  body:
    if g.name == "": raise newException(ValueError, "empty")
    g.name & "!"


suite "throw works across routine kinds":
  test "proc with expression body assigns result through the try/except wrap":
    # Covers the explicitResultBody fix: a value-returning routine with an expression
    # body and a throw clause must still assign the trailing expression to result on
    # every backend (JS codegen #11354/#19270 class).
    proc exprBody(n: int): int {.contractual.} =
      throw(ValueError):
        n > 0
      body:
        n + 1
    check exprBody(5) == 6
    check exprBody(0) == 1

  test "func with a throw clause":
    func fconst(n: int): int {.contractual.} =
      throw(ValueError):
        n >= 0
      body:
        if n < 0: raise newException(ValueError, "neg")
        n
    check fconst(3) == 3
    try:
      discard fconst(-1)  # ValueError raised, cond n>=0 false -> defect
      fail()
    except ExceptionContractDefect:
      discard

  test "method with a throw clause":
    check speak(Greeter(name: "hi")) == "hi!"
    try:
      discard speak(Greeter(name: ""))
      fail()
    except ExceptionContractDefect:
      discard