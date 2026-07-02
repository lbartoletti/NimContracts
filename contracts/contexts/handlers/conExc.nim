#
# Exception contracts (Phase I)
#
# ``throw(E): cond`` declares that if exception ``E`` escapes the routine, ``cond``
# must hold; otherwise ``ExceptionContractDefect`` is raised in its place. Several
# ``throw`` clauses may appear (one per exception type). They are not normal
# sections (there can be several, and ``throw`` is not a section keyword): the
# ``contractual`` routine handler pre-scans them out of the body and ``handle``
# wraps the body in a ``try/except`` with one branch per clause.
#
# ``cond`` is evaluated in the ``except`` handler, where parameters, locals and
# ``result`` are in scope. ``old`` is not supported in v1 (documented): old values
# are computed before the handler runs.
#

proc isThrowCall(n: NimNode): bool =
  ## Whether ``n`` is a ``throw(E): cond`` clause:
  ## ``Call[Ident "throw", <ExcType>, StmtList[cond]]``.
  if n.kind != nnkCall: return false
  if n.len != 3: return false
  if n[0].kind notin {nnkIdent, nnkSym}: return false
  if ($n[0]) != "throw": return false
  if n[1].kind == nnkEmpty: return false   # exception type must be present
  if n[2].kind != nnkStmtList: return false
  result = true

proc containsOldValue(n: NimNode): bool =
  ## Whether ``n`` references an ``old`` value (the backtick `` `x` `` syntax,
  ## parsed as ``nnkAccQuoted``). ``throw`` conditions are evaluated when ``E``
  ## is caught, where only the *current* state is meaningful; ``old`` values are
  ## captured before the routine runs and are not wired into the except handler,
  ## so ``contractInstance`` would silently rewrite `` `x` `` to the current ``x``
  ## and the condition would evaluate against the wrong state (B3). The guard in
  ## ``collectThrows`` rejects this clearly rather than producing a silent lie.
  if n == nil: return false
  if n.kind == nnkAccQuoted: return true
  for c in n.children:
    if c.containsOldValue: return true
  result = false

proc collectThrows(code: NimNode): seq[(NimNode, NimNode)] =
  ## Collect every ``throw(E): cond`` clause at the top level of a routine body,
  ## returning ``(exceptionTypeNode, condStmtList)`` pairs. Used by ``conProc``
  ## before ``contextHandle`` so the clauses are stripped before section
  ## validation (``throw`` is not a section keyword).
  result = @[]
  let stmts = blockStatements(code)
  if stmts == nil: return
  for child in stmts.children:
    if child.isThrowCall:
      let conds = child[2]
      if conds.containsOldValue:
        error("'old' (backtick) is not supported in a throw(E) condition; the " &
          "condition is evaluated when E is caught, against the current state. " &
          "Use a var parameter to observe state changes.", child)
      result.add (child[1], conds)

proc stripThrows(code: NimNode) =
  ## Remove top-level ``throw(E): cond`` clauses from a routine body in place:
  ## they are consumed by ``collectThrows`` and must not reach the output (the
  ## bare ``throw`` is not a defined routine outside the macro).
  let stmts = blockStatements(code)
  if stmts == nil: return
  var i = 0
  while i < stmts.len:
    if stmts[i].isThrowCall:
      stmts.del(i)
    else:
      i += 1

proc wrapThrows(body: NimNode,
                throws: seq[(NimNode, NimNode)]): NimNode {.compileTime.} =
  ## Wrap ``body`` in a ``try/except`` with one branch per ``throw(E): cond``
  ## clause: if ``E`` escapes, ``cond`` is checked (via ``contractInstance``);
  ## if it fails, ``ExceptionContractDefect`` is raised (replacing ``E``),
  ## otherwise ``E`` is re-raised as-is. Returns ``body`` unchanged when there
  ## are no clauses.
  if throws.len == 0: return body
  result = newNimNode(nnkTryStmt)
  let tryBody = if body.kind == nnkStmtList: body else: newStmtList(body)
  result.add tryBody
  for (excType, conds) in throws:
    let ctxMsg = newLit(" (on throw of " & ($excType) & ")")
    let check = contractInstance(ident(ExceptionContractDefect.name), conds, ctxMsg)
    let branch = newNimNode(nnkExceptBranch)
    branch.add excType
    let branchBody = newStmtList()
    if check != nil: branchBody.add check
    branchBody.add newNimNode(nnkRaiseStmt).add(newEmptyNode())  # bare `raise`
    branch.add branchBody
    result.add branch