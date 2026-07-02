#
# Runtime tests for the loop variant ``variant:`` (Phase M, SPARK Loop_Variant).
#
# A loop variant is a single integer expression that must strictly decrease and
# stay >= 0 across each iteration, establishing termination. SPARK proves it;
# NimContracts checks it at runtime (raising ``LoopVariantDefect``). v1: the
# variant must be an ``int`` expression and is re-evaluated each iteration, so
# it must be pure.

import std/[strutils, unittest]
import contracts

suite "variant: loop termination (runtime)":
  test "a decreasing non-negative variant does not raise":
    var i = 10
    contractual:
      while i > 0:
        invariant:
          i >= 0
        variant:
          i
        body:
          i -= 1
    check i == 0

  test "a for-loop variant over the loop variable decreases correctly":
    var s = 0
    contractual:
      for j in 0 ..< 5:
        variant:
          5 - j
        body:
          s += j
    check s == 10  # 0+1+2+3+4

  test "a constant variant (never decreases) raises LoopVariantDefect":
    var i = 0
    try:
      contractual:
        while i < 3:
          variant:
            5
          body:
            i += 1
      fail()
    except LoopVariantDefect as e:
      check "variant" in e.msg
      check "5" in e.msg

  test "an increasing variant raises LoopVariantDefect":
    var i = 0
    try:
      contractual:
        while i < 3:
          variant:
            i
          body:
            i += 1
      fail()
    except LoopVariantDefect:
      discard

  test "a variant that goes negative raises LoopVariantDefect":
    var i = 0
    try:
      contractual:
        while i < 5:
          variant:
            -i
          body:
            i += 1
      fail()
    except LoopVariantDefect:
      discard

  test "a variant already negative on the first iteration raises immediately":
    var i = 0
    try:
      contractual:
        while i < 1:
          variant:
            -1
          body:
            i += 1
      fail()
    except LoopVariantDefect:
      discard

  test "invariant and variant coexist":
    var i = 0
    contractual:
      while i < 5:
        invariant:
          i >= 0
        variant:
          5 - i
        body:
          i += 1
    check i == 5