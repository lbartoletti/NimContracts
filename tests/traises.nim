import std/unittest
import contracts

type BodyDefect = object of Defect

func checkedIdentity(value: int): int {.contractual, raises: [].} =
  ensure:
    result == value
  body:
    value

func invalidIdentity(value: int): int {.contractual, raises: [].} =
  ensure:
    result != value
  body:
    value

proc raiseDefect(): int {.contractual, raises: [].} =
  ensure:
    result > 0
  body:
    raise newException(BodyDefect, "body defect")

proc raiseValueError(): int {.contractual, raises: [ValueError].} =
  ensure:
    result > 0
  body:
    raise newException(ValueError, "body exception")

proc raiseDeclared(kind: bool): int {.
    contractual, raises: [ValueError, OSError].} =
  ensure:
    result > 0
  body:
    if kind:
      raise newException(ValueError, "value error")
    raise newException(OSError, "OS error")

suite "contracts preserve declared raises effects":
  test "raises: [] func keeps its effect and checks its postcondition":
    check checkedIdentity(42) == 42
    when defined(release):
      check invalidIdentity(42) == 42
    else:
      expect PostConditionDefect:
        discard invalidIdentity(42)

  test "a Defect is propagated without being masked by the postcondition":
    try:
      discard raiseDefect()
      fail()
    except BodyDefect as defect:
      check defect.msg == "body defect"
    except PostConditionDefect:
      fail()

  test "a declared exception is propagated without being masked":
    try:
      discard raiseValueError()
      fail()
    except ValueError as exception:
      check exception.msg == "body exception"
    except PostConditionDefect:
      fail()

  test "each type in a raises list preserves its own effect":
    for kind in [false, true]:
      try:
        discard raiseDeclared(kind)
        fail()
      except ValueError as exception:
        check kind
        check exception.msg == "value error"
      except OSError as exception:
        check not kind
        check exception.msg == "OS error"
      except PostConditionDefect:
        fail()
