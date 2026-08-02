#
# Regression tests for issue #20: doc comments are lost from `nim doc` output
# when a contractual routine has a `body:` (or any contract) section.
#

# `nim doc` is driven via `osproc`, which is not available on the JS backend;
# restrict this test to native backends.
when not defined(js):
  import std/[unittest, os, osproc, strutils]

  const ProjectRoot = parentDir(parentDir(currentSourcePath()))

  proc docgenSource: string =
    ## A source file exercising doc comments with and without `body:`.
    result = """
import contracts

proc foo*() {.contractual.} =
  ## docs for foo go here
  echo "foo"

proc bar*() {.contractual.} =
  ## docs for bar go here
  body:
    echo "bar"

proc baz*(x: int): int {.contractual.} =
  ## docs for baz go here
  require:
    x >= 0
  ensure:
    result == x + 1
  body:
    x + 1
"""

  proc generatedDocsHtml: string =
    let workDir = getTempDir() / "tdoc20_" & $getCurrentProcessId()
    createDir(workDir)
    let srcFile = workDir / "src.nim"
    writeFile(srcFile, docgenSource())
    let htmlFile = workDir / "out.html"
    let cmd = quoteShell(getCurrentCompilerExe()) &
      " doc --path:" & quoteShell(ProjectRoot) &
      " -o:" & quoteShell(htmlFile) &
      " " & quoteShell(srcFile)
    let (outp, rc) = execCmdEx(cmd)
    doAssert rc == 0, "nim doc failed (" & $rc & "): " & outp
    result = readFile(htmlFile)

  suite "doc comments (#20)":
    test "contractual routine keeps its doc comment with body section":
      let html = generatedDocsHtml()
      check html.contains("docs for bar go here")
      check html.contains("docs for foo go here")
      check html.contains("docs for baz go here")
