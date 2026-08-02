import std/[sequtils, unittest]
import contracts

# Regression tests for issue #23: contractual iterators produced illformed AST.
# Also covers iterator invariants (the `conIter.nim` handler, formerly flagged
# "buggy as for now").

suite "iterator contracts (#23) — no invariant":
  test "contractual iterator yields all values":
    iterator contractualCountUp(a, b: int): int {.contractual.} =
      require:
        a <= b
      body:
        for i in a .. b:
          yield i

    var collected: seq[int] = @[]
    for i in contractualCountUp(1, 5):
      collected.add(i)
    check collected == @[1, 2, 3, 4, 5]

  test "contractual iterator precondition violation raises":
    iterator contractualCountUp(a, b: int): int {.contractual.} =
      require:
        a <= b
      body:
        for i in a .. b:
          yield i

    expect(PreConditionDefect):
      for i in contractualCountUp(5, 1):
        discard i

  test "contractual iterator with postcondition":
    iterator evens(n: int): int {.contractual.} =
      require:
        n >= 0
      ensure:
        true
      body:
        var i = 0
        while i <= n:
          yield i
          i += 2

    var collected: seq[int] = @[]
    for i in evens(6):
      collected.add(i)
    check collected == @[0, 2, 4, 6]

suite "iterator contracts (#23) — invariant":
  test "invariant without old values holds":
    iterator adjacent(a: openArray[int]): (int, int) {.contractual.} =
      require:
        a.len >= 2
      invariant:
        a.len >= 2
      body:
        var i = 0
        while i + 1 < a.len:
          yield (a[i], a[i + 1])
          i += 2

    let data = [1, 2, 3, 4]
    var collected: seq[(int, int)] = @[]
    for p in adjacent(data):
      collected.add(p)
    check collected == @[(1, 2), (3, 4)]

  test "invariant violation on a later yield raises LoopInvariantDefect":
    iterator badAdj(a: openArray[int]): (int, int) {.contractual.} =
      require:
        a.len >= 2
      invariant:
        i < 2
      body:
        var i = 0
        while i + 1 < a.len:
          yield (a[i], a[i + 1])
          i += 2

    let data = [1, 2, 3, 4]
    var collected: seq[(int, int)] = @[]
    expect(LoopInvariantDefect):
      for p in badAdj(data):
        collected.add(p)
    check collected == @[(1, 2)]  # raises before the 2nd yield is collected

suite "iterator contracts — invariant referencing old values (`` `yielded ``)":
  # Old values in iterator invariants rely on ``system.deepCopy``; under Nim
  # 2.x's default ``--mm:orc`` that needs ``--deepcopy:on`` to compile (the
  # ``nimble tests`` task enables it). On ``--mm:refc`` deepCopy is always
  # available. The one-argument ``deepCopy(value)`` form is used so the JS
  # backend's polyfill (which cannot mutate a primitive ``var`` through the
  # two-argument form) also captures the previous value.

  test "yielded value strictly increases across yields":
    iterator ascending(n: int): int {.contractual.} =
      require:
        n >= 0
      invariant:
        `yielded` < yielded
      body:
        for i in 1 .. n:
          yield i

    var collected: seq[int] = @[]
    for i in ascending(5):
      collected.add(i)
    check collected == @[1, 2, 3, 4, 5]

  test "invariant referencing old value detects a non-increasing yield":
    iterator badAsc(n: int): int {.contractual.} =
      require:
        n >= 0
      invariant:
        `yielded` < yielded
      body:
        for i in countdown(n, 1):
          yield i

    expect(LoopInvariantDefect):
      for i in badAsc(3):
        discard i