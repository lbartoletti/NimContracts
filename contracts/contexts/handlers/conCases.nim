#
# Contract cases (SPARK ``Contract_Cases``)
#
# ``cases:`` declares a set of ``(guard) => ensure: <cond>`` cases: a runtime
# postcondition that branches on the case guards. SPARK proves disjointness and
# completeness statically; NimContracts checks at runtime that exactly one guard
# holds, and that the matching case's ``ensure`` is satisfied. If zero or more
# than one guard holds, ``ContractCaseDefect`` is raised (completeness /
# disjointness violation); if the matching case's ``ensure`` fails,
# ``PostConditionDefect`` is raised (it is a postcondition).
#
# Like ``throw``/``modifies``, ``cases`` is not a section keyword (its body is a
# list of sub-cases, not a single condition list), so ``conProc`` pre-scans and
# strips it before ``checkContractual``, and ``handle`` builds the deferred exit
# check. Guards and ensures may reference ``old`` values (captured alongside the
# postcondition's old values), ``result`` and parameters (evaluated at exit).
#
# Syntax (each case is a colon-call whose head is the parenthesized guard):
#   cases:
#     (x == 0):
#       ensure: result == 0
#     (x > 0):
#       ensure: result == x - 1
#

proc isCasesCall(n: NimNode): bool =
  ## Whether ``n`` is a ``cases: <StmtList>`` clause.
  if n.kind != nnkCall: return false
  if n.len != 2: return false
  if n[0].kind notin {nnkIdent, nnkSym}: return false
  if ($n[0]) != "cases": return false
  if n[1].kind != nnkStmtList: return false
  result = true

proc isCaseEnsureCall(n: NimNode): bool =
  ## Whether ``n`` is an ``ensure: <StmtList>`` section (the sole legal content
  ## of a contract-case body in v1).
  if n.kind != nnkCall: return false
  if n.len != 2: return false
  if n[0].kind notin {nnkIdent, nnkSym}: return false
  if ($n[0]) != "ensure": return false
  if n[1].kind != nnkStmtList: return false
  result = true

proc collectCases(code: NimNode): seq[(NimNode, NimNode)] =
  ## Collect the ``(guard, ensureConds)`` pairs of a top-level ``cases:`` clause
  ## in a routine body. ``ensureConds`` is the case's ``ensure:`` section's
  ## condition StmtList. Used by ``conProc`` before ``contextHandle`` (``cases``
  ## is not a section keyword, so it must be consumed before section validation).
  result = @[]
  let stmts = blockStatements(code)
  if stmts == nil: return
  for child in stmts.children:
    if child.isCasesCall:
      for cas in child[1].children:
        if cas.kind != nnkCall or cas.len != 2:
          error("contract cases: each case must be written as " &
            "'(guard): ensure: <cond>'", cas)
        let guard = cas[0]
        let body = cas[1]
        if body.kind != nnkStmtList or body.len != 1 or
           not body[0].isCaseEnsureCall:
          error("contract cases: each case body must contain a single " &
            "'ensure:' section", body)
        result.add (guard, body[0][1])

proc stripCases(code: NimNode) =
  ## Remove a top-level ``cases:`` clause from a routine body in place (consumed
  ## by ``collectCases``; must not reach the output -- ``cases`` is not a
  ## defined routine outside the macro, and ``checkContractual`` would reject it
  ## as an unknown section).
  let stmts = blockStatements(code)
  if stmts == nil: return
  var i = 0
  while i < stmts.len:
    if stmts[i].isCasesCall: stmts.del(i) else: i += 1

proc buildCasesCheck(casesClauses: seq[(NimNode,
    NimNode)]): NimNode {.compileTime.} =
  ## Build the deferred exit check for SPARK ``Contract_Cases``: count how many
  ## case guards hold; if not exactly one, raise ``ContractCaseDefect`` (a
  ## completeness/disjointness violation); otherwise check the matching case's
  ## ``ensure`` (via ``contractInstance`` -> ``PostConditionDefect`` on failure).
  result = newStmtList()
  let countSym = genSym(nskVar, "caseMatchCount")
  let idxSym = genSym(nskVar, "caseMatchedIdx")
  result.add newVarStmt(countSym, newIntLitNode(0))
  result.add newVarStmt(idxSym, newIntLitNode(-1))
  # Evaluate every guard (post-state: result/params/old in scope) and count
  # matches. All guards are evaluated (not first-match) so an overlap is caught.
  for k, clause in casesClauses:
    let (guard, ensure) = clause
    var g = guard
    if g.kind == nnkPar and g.len == 1: g = g[0]
    # Rewrite `` `x` `` old-value refs to the captured old-value idents.
    g = g.copyNimTree.oldValToIdent
    let branch = newStmtList(
      newCall(ident"inc", countSym),
      newAssignment(idxSym, newIntLitNode(k)))
    result.add newIfStmt((g, branch))
  # Exactly one guard must hold; else the contract_cases structure is violated.
  let countMsg = strConcat(
    newLit("contract cases: expected exactly one applicable case, got "),
    newNimNode(nnkPrefix).add(ident"$", countSym))
  let countRaise = newNimNode(nnkRaiseStmt).add(
    newCall(ident"newException", ident(ContractCaseDefect.name), countMsg))
  result.add newIfStmt((infix(countSym, "!=", newIntLitNode(1)), countRaise))
  # Check the matching case's ensure (only reachable when matchCount == 1, so
  # exactly one ``idxSym == k`` branch fires).
  let casesIf = newNimNode(nnkIfStmt)
  for k, clause in casesClauses:
    let (guard, ensure) = clause
    let cond = infix(idxSym, "==", newIntLitNode(k))
    let ensureCheck = contractInstance(ident(PostConditionDefect.name), ensure)
    let branchBody = if ensureCheck != nil: newStmtList(
        ensureCheck) else: newStmtList()
    casesIf.add newNimNode(nnkElifBranch).add(cond, branchBody)
  result.add casesIf
