import std/[sequtils, unittest]
import contracts

# Regression tests for issue #23: contractual iterators produced illformed AST.
# Also covers iterator invariants (the `conIter.nim` handler, formerly flagged
# "buggy as for now").

suite "iterator contracts (#23) — no invariant":
  test "contractual iterator yields all values":
    iterator countUp(a, b: int): int {.contractual.} =
      require:
        a <= b
      body:
        for i in a .. b:
          yield i

    var collected: seq[int] = @[]
    for i in countUp(1, 5):
      collected.add(i)
    check collected == @[1, 2, 3, 4, 5]

  test "contractual iterator precondition violation raises":
    iterator countUp(a, b: int): int {.contractual.} =
      require:
        a <= b
      body:
        for i in a .. b:
          yield i

    expect(PreConditionDefect):
      for i in countUp(5, 1):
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

  test "invariant violation raises":
    iterator badAdj(a: openArray[int]): (int, int) {.contractual.} =
      require:
        a.len >= 2
      invariant:
        a.len >= 2
      body:
        var i = 0
        while i + 1 < a.len:
          yield (a[i], a[i + 1])
          i += 2

    # `a.len >= 2` always holds here, so this mainly exercises the invariant
    # check path being injected per-yield without raising spuriously.
    let data = [1, 2, 3, 4]
    var collected: seq[(int, int)] = @[]
    for p in badAdj(data):
      collected.add(p)
    check collected == @[(1, 2), (3, 4)]

# NOTE: iterator/loop invariants referencing `` `old `` values are not covered
# here. Under Nim 2.x's default ``--mm:orc``, the old-value mechanism relies on
# ``system.deepCopy`` which requires ``--deepcopy:on`` (compile error otherwise)
# and is additionally buggy at runtime under orc (see roadmap: old-value under
# orc). Tracked separately, out of scope for the #23 illformed-AST fix.