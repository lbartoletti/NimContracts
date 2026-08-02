#
# Runtime tests for the write-frame contract ``modifies:`` (v1).
#
# ``modifies:`` is a *compile-time* check (no runtime effect): the macro rejects
# writes to globals not listed in the clause. These tests exercise the runtime
# side -- that a routine declaring ``modifies:`` still compiles and behaves
# correctly (the check never spuriously fires, and listed writes run). The
# compile-time rejections are pinned in ``tests/tnegative.nim``.
#
# v1 scope: writes only (plain ``=``, field, index, augmented). Reads are not
# checked; calls are not flow-analyzed (documented limitations).

import std/unittest
import contracts

var
  counter = 0
  acc = 0

type Box = object
  v: int

var box = Box(v: 0)

suite "modifies: write frame (runtime behaviour)":
  test "writing a listed global (plain assignment) runs":
    proc bump(n: int) {.contractual.} =
      require:
        n > 0
      modifies:
        counter
      body:
        counter = n
    counter = 0
    bump(7)
    check counter == 7

  test "writing a listed global via augmented assignment runs":
    proc addAcc(n: int) {.contractual.} =
      require:
        n > 0
      modifies:
        acc
      body:
        acc += n
    acc = 10
    addAcc(5)
    check acc == 15

  test "writing a listed global via field access runs":
    proc setBox(n: int) {.contractual.} =
      require:
        n > 0
      modifies:
        box
      body:
        box.v = n
    box = Box(v: 0)
    setBox(42)
    check box.v == 42

  test "a var parameter is writable without being listed in modifies":
    proc mutate(outp: var int; n: int) {.contractual.} =
      require:
        n > 0
      modifies:
        counter
      body:
        outp = n
        counter = n
    var o = 0
    counter = 0
    mutate(o, 9)
    check o == 9
    check counter == 9

  test "local variables and result are not affected by the frame":
    proc compute(n: int): int {.contractual.} =
      require:
        n > 0
      ensure:
        result == n * 2
      modifies:
        counter
      body:
        var local = n
        local = local + n
        counter = local
        result = local
    counter = 0
    check compute(3) == 6
    check counter == 6

  test "a tuple-unpacked local is not flagged as an unlisted global write":
    proc split(n: int): int {.contractual.} =
      require:
        n > 0
      modifies:
        counter
      body:
        let (q, r) = (n div 2, n mod 2)
        var q2 = q
        q2 = q2 + 1
        counter = q2
        result = q2 + r
    counter = 0
    check split(7) == 5
    check counter == 4

  test "a user-defined comparison operator ending in '=' (e.g. ~=) is not treated as a write":
    proc `~=`(a, b: float): bool = abs(a - b) < 0.01
    var target: float
    proc checkClose(x: float) {.contractual.} =
      modifies:
        target
      body:
        target = x
        discard (1.0 ~= x)
    checkClose(1.0)
    check target == 1.0

  test "a for-loop variable is not flagged as an unlisted global write":
    proc sumUp(n: int): int {.contractual.} =
      require:
        n > 0
      modifies:
        counter
      body:
        for i in 0 .. n:
          var j = i
          inc j
          counter = j
        result = counter
    counter = 0
    check sumUp(3) == 4
    check counter == 4

  test "writing an indexed element of a listed global sequence runs":
    var gseq = @[0, 0, 0]
    proc setElem(i, v: int) {.contractual.} =
      modifies:
        gseq
      body:
        gseq[i] = v
    setElem(1, 42)
    check gseq == @[0, 42, 0]

  test "writing a listed global inside a nested if within a while runs":
    proc countTo(n: int) {.contractual.} =
      modifies:
        counter
      body:
        var i = 0
        while i < n:
          if i mod 2 == 0:
            counter = i
          inc i
    counter = 0
    countTo(5)
    check counter == 4