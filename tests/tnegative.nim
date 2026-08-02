#
# Negative-compile harness pinning the silent-footgun guards (B2, B3).
#
# These guards are compile-time ``error()`` calls: a snippet that triggers one
# is *meant* to fail compilation, so it cannot live as a standalone file under
# ``tests/`` (the ``tests`` task compiles every ``*.nim`` there). Instead this
# runner embeds the snippets as strings, writes each to a temp file, compiles it
# with the same compiler the suite uses, and asserts:
#   - the negative snippet fails to compile, with the expected message, and
#   - the matching positive snippet still compiles (so the guard cannot silently
#     over-reject valid code).
#
# Covers:
#   B2 -- ``invariant(T)`` on a non-plain-object (``ref object``/``distinct``)
#          is rejected clearly instead of silently producing a broken check.
#   B3 -- a ``throw(E)`` condition using ``old`` (backtick) is rejected clearly
#          instead of silently evaluating against the wrong state.

import std/[os, osproc, strutils, tempfiles, unittest]

const
  root = currentSourcePath.parentDir.parentDir # repo root (tests/ -> repo)
  nim = getCurrentCompilerExe()

# Snippets compiled as standalone files. ``--noNimblePath`` + ``--path:root``
# force resolution to the local fork (an installed ``contracts`` package must
# not shadow it), matching how the suite compiles the rest of the tests.

const b2RefObject = """
import contracts
contractual:
  type Node = ref object of RootObj
    val: int
  invariant(Node):
    val > 0
  proc useN(n: Node): int =
    body: n.val
"""

const b2Distinct = """
import contracts
contractual:
  type Tag = distinct int
  invariant(Tag):
    true
"""

const b2PlainObject = """
import contracts
contractual:
  type Counter = object
    x: int
  invariant(Counter):
    x > 0
  proc setX(c: var Counter; n: int) =
    body: c.x = n
var c = Counter(x: 1)
setX(c, 5)
"""

const b2DuplicateInvariant = """
import contracts
contractual:
  type Foo = object
    x: int
  invariant(Foo):
    x > 0
  invariant(Foo):
    x < 100
"""

const b3ThrowWithOld = """
import contracts
contractual:
  proc p(x: int): int =
    throw(ValueError):
      `x` > 0
    body:
      raise newException(ValueError, "x")
"""

const b3ThrowWithoutOld = """
import contracts
contractual:
  proc p(x: int): int =
    throw(ValueError):
      x > 0
    body:
      if x < 0: raise newException(ValueError, "x")
      x
echo p(5)
"""

# Frame conditions: ``modifies:`` rejects writes to globals not listed.
const frameUndeclaredWrite = """
import contracts
var g = 0
var g2 = 0
contractual:
  proc p(n: int) =
    require:
      n > 0
    modifies:
      g
    body:
      g = n
      g2 = n
p(5)
"""

const frameUndeclaredAugWrite = """
import contracts
var acc = 0
var counter = 0
contractual:
  proc p(n: int) =
    modifies:
      counter
    body:
      acc += n
p(5)
"""

const frameDeclaredWriteOk = """
import contracts
var g = 0
var box: tuple[v: int]
contractual:
  proc p(n: int) =
    require:
      n > 0
    modifies:
      g
      box
    body:
      g = n
      box.v = n
      g += 1
p(5)
echo g
echo box.v
"""

const frameNoClauseUnchecked = """
import contracts
var g = 0
contractual:
  proc p(n: int) =
    body:
      g = n
p(5)
echo g
"""

# Loop variant: ``variant:`` is a loop section, not a proc section; and
# it must be a single expression.
const variantOnProc = """
import contracts
contractual:
  proc p(n: int) =
    variant:
      n
    body:
      discard
p(1)
"""

const variantMultiExpr = """
import contracts
var i = 0
contractual:
  while i < 3:
    variant:
      i
      i + 1
    body:
      i += 1
"""

# Contract cases: ``cases:`` is a proc section (not a loop section),
# and each case must be a single ``ensure:`` section.
const casesOnLoop = """
import contracts
contractual:
  var i = 0
  while i < 3:
    cases:
      (i == 0):
        ensure: i == 0
    body:
      i += 1
"""

const casesCaseWithoutEnsure = """
import contracts
contractual:
  proc p(x: int): int =
    cases:
      (x == 0):
        result == 0
    body:
      x
p(0)
"""

const casesPositive = """
import contracts
contractual:
  proc p(x: int): int =
    require:
      x >= 0
    cases:
      (x == 0):
        ensure: result == 0
      (x > 0):
        ensure: result == x - 1
    body:
      if x == 0: 0 else: x - 1
echo p(5)
"""

# Ghost discipline: a symbol declared in a ``ghost:`` block may not be
# referenced from the real ``body:`` (it compiles away in release, so such a
# leak would surface as a confusing "undeclared identifier" only in release).
# The macro rejects it at compile time in debug, naming the leaked symbol.
const ghostVarLeakInBody = """
import contracts
contractual:
  ghost:
    var Gflag = true
  proc p() =
    require: Gflag
    body:
      Gflag = false
p()
"""

const ghostProcLeakInBody = """
import contracts
contractual:
  ghost:
    proc ghostFn(): bool = true
  proc p(): bool =
    require: ghostFn()
    body: ghostFn()
echo p()
"""

const ghostPositive = """
import contracts
contractual:
  ghost:
    var Gflag = true
  proc p() =
    require: Gflag
    body:
      ghost:
        Gflag = false
p()
"""

const ghostConstLeakInBody = """
import contracts
contractual:
  ghost:
    const Gc: int = 5
  proc p(): int =
    require: Gc > 0
    body: Gc
echo p()
"""

const ghostPragmaVarLeakInBody = """
import contracts
contractual:
  ghost:
    var flag {.used.} = true
  proc p() =
    require: flag
    body:
      discard flag
p()
"""

const ghostRefInNestedLoopInvariant = """
import contracts
var a = 0
var b = 4
contractual:
  ghost:
    var Gflag = true
  while a < b:
    invariant:
      Gflag
    body:
      a += 1
echo a
"""

# Const-fold proof, gated by ``-d:contractsProve``: a constant
# condition is checked at compile time -- provably true -> dropped, provably
# false -> compile error naming the condition; non-constant -> runtime check.
const proveFalseRequire = """
import contracts
const lo = 0
const hi = 100
contractual:
  proc p(x: int): int =
    require: lo > hi
    body: x
echo p(5)
"""

const proveTrueRequire = """
import contracts
const lo = 0
const hi = 100
contractual:
  proc p(x: int): int =
    require: lo <= hi
    body: x
echo p(5)
"""

const proveNonConstRequire = """
import contracts
contractual:
  proc p(x: int): int =
    require: x >= 0
    body: x
echo p(5)
"""

proc compile(snippet: string; defines = ""): tuple[output: string, exitCode: int] =
  ## Compile ``snippet`` (written to a temp file) with the suite's compiler,
  ## returning the combined stdout+stderr and the exit code. ``defines`` is
  ## extra CLI text appended to the ``nim c`` invocation (e.g.
  ## ``" -d:contractsProve"``) for gated-feature snippets.
  let dir = createTempDir("nimcontracts_neg_", "")
  defer: removeDir(dir)
  let src = dir / "neg.nim"
  writeFile(src, snippet)
  let
    outBin = dir / "neg"
    cmd = nim.quoteShell & " c --noNimblePath --path:" & root.quoteShell &
          " --nimcache:" & (dir / "nimcache").quoteShell &
          " -o:" & outBin.quoteShell & defines & " " & src.quoteShell
  result = execCmdEx(cmd)


suite "B2: invariant on a non-plain-object is rejected":
  test "ref object invariant fails to compile with a clear message":
    let (outp, code) = compile(b2RefObject)
    check code != 0
    check "invariant for 'Node'" in outp
    check "ref object" in outp

  test "distinct type invariant fails to compile with a clear message":
    let (outp, code) = compile(b2Distinct)
    check code != 0
    check "invariant for 'Tag'" in outp
    check "not supported" in outp

  test "plain object invariant still compiles (no over-rejection)":
    let (outp, code) = compile(b2PlainObject)
    check code == 0
    check "Error" notin outp

  test "a duplicate invariant(T) for the same type fails to compile with a clear message":
    let (outp, code) = compile(b2DuplicateInvariant)
    check code != 0
    check "duplicate 'invariant(Foo)'" in outp


suite "B3: old value in a throw condition is rejected":
  test "throw with old fails to compile with a clear message":
    let (outp, code) = compile(b3ThrowWithOld)
    check code != 0
    check "'old'" in outp
    check "throw(E)" in outp

  test "throw without old still compiles (no over-rejection)":
    let (outp, code) = compile(b3ThrowWithoutOld)
    check code == 0
    check "Error" notin outp


suite "modifies: write frame":
  test "plain write of an unlisted global fails to compile":
    let (outp, code) = compile(frameUndeclaredWrite)
    check code != 0
    check "modifies:" in outp
    check "g2" in outp

  test "augmented write (+=) of an unlisted global fails to compile":
    let (outp, code) = compile(frameUndeclaredAugWrite)
    check code != 0
    check "modifies:" in outp
    check "acc" in outp

  test "writes to listed globals (plain, field, augmented) compile":
    let (outp, code) = compile(frameDeclaredWriteOk)
    check code == 0
    check "Error" notin outp

  test "a routine with no modifies: clause is unchecked (backward compatible)":
    let (outp, code) = compile(frameNoClauseUnchecked)
    check code == 0
    check "Error" notin outp


suite "variant: loop variant":
  test "variant: on a proc is rejected (loop section only)":
    let (outp, code) = compile(variantOnProc)
    check code != 0
    check "variant" in outp

  test "variant: with more than one expression is rejected":
    let (outp, code) = compile(variantMultiExpr)
    check code != 0
    check "variant" in outp
    check "exactly one" in outp


suite "cases: contract cases":
  test "cases: on a loop is rejected (proc section only)":
    let (outp, code) = compile(casesOnLoop)
    check code != 0
    check "cases" in outp

  test "a case without an ensure: section is rejected":
    let (outp, code) = compile(casesCaseWithoutEnsure)
    check code != 0
    check "ensure" in outp

  test "well-formed cases: still compiles (no over-rejection)":
    let (outp, code) = compile(casesPositive)
    check code == 0
    check "Error" notin outp


suite "ghost discipline":
  test "a ghost var referenced in the real body is rejected":
    let (outp, code) = compile(ghostVarLeakInBody)
    check code != 0
    check "ghost" in outp
    check "Gflag" in outp

  test "a ghost proc called in the real body is rejected":
    let (outp, code) = compile(ghostProcLeakInBody)
    check code != 0
    check "ghost" in outp
    check "ghostFn" in outp

  test "ghost symbols used only in contracts/ghost blocks still compile":
    let (outp, code) = compile(ghostPositive)
    check code == 0
    check "Error" notin outp

  test "a ghost const referenced in the real body is rejected":
    let (outp, code) = compile(ghostConstLeakInBody)
    check code != 0
    check "ghost" in outp
    check "Gc" in outp

  test "a pragma-annotated ghost var referenced in the real body is rejected":
    let (outp, code) = compile(ghostPragmaVarLeakInBody)
    check code != 0
    check "ghost" in outp
    check "flag" in outp

  test "a ghost var referenced in a loop invariant nested in the real body still compiles":
    let (outp, code) = compile(ghostRefInNestedLoopInvariant)
    check code == 0
    check "Error" notin outp


suite "const-fold proof (-d:contractsProve)":
  test "a provably-false require is a compile error in prove mode":
    let (outp, code) = compile(proveFalseRequire, " -d:contractsProve")
    check code != 0
    check "provably false" in outp

  test "a provably-true require compiles in prove mode (dropped)":
    let (outp, code) = compile(proveTrueRequire, " -d:contractsProve")
    check code == 0
    check "Error" notin outp

  test "a non-constant require compiles in prove mode (runtime fallback)":
    let (outp, code) = compile(proveNonConstRequire, " -d:contractsProve")
    check code == 0
    check "Error" notin outp

  test "prove OFF: a constant-false require compiles (runtime check)":
    let (outp, code) = compile(proveFalseRequire)
    check code == 0
    check "Error" notin outp

  test "prove ON + release: the const-fold check is ghost-gated away, so a provably-false require still compiles":
    let (outp, code) = compile(proveFalseRequire, " -d:release -d:contractsProve")
    check code == 0
    check "provably false" notin outp
