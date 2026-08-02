#
# Procedures and converters
#

proc proceduralContract(thisNode: NimNode,
                        invs: Table[string, TypeInvariant]): NimNode =
  ## Handles contracts for procedures, converters, methods and funcs.
  ##
  ## Also injects type-invariant checks for parameters and the
  ## return type whose type matches a type invariant declared in the same
  ## ``contractual`` block:
  ##   - ``var T`` parameter -> invariant checked at entry AND at exit (defer)
  ##   - ``T`` value parameter -> invariant checked at entry only
  ##   - return type ``T``    -> invariant checked at exit (defer) on ``result``
  # Exception contracts: pre-scan ``throw(E): cond`` clauses out of
  # the body BEFORE ``contextHandle`` runs ``checkContractual`` (``throw`` is
  # not a section keyword); store them so the handler can pass them to ``handle``
  # which wraps the body in a try/except.
  let throws = collectThrows(thisNode)
  stripThrows(thisNode)
  # Frame conditions (v1): pre-scan ``modifies:`` out of the body
  # BEFORE ``contextHandle`` runs ``checkContractual`` (``modifies`` is not a
  # section keyword), then run the compile-time write-frame check. Opt-in: a
  # routine with no ``modifies:`` clause is unchecked (backward compatible).
  let modSet = collectModifies(thisNode)
  stripModifies(thisNode)
  checkModifies(thisNode, modSet)
  # Contract cases: pre-scan ``cases:`` out of the body BEFORE
  # ``contextHandle`` runs ``checkContractual`` (``cases`` is not a section
  # keyword; its body is a list of sub-cases); store them so the handler can
  # pass them to ``handle`` which builds the deferred exit check.
  let casesClauses = collectCases(thisNode)
  stripCases(thisNode)
  contextHandle(thisNode, @ContractKeywordsProc) do (it: Context):
    it.throws = throws
    it.cases = casesClauses

    # Contract-case guards/ensures are post-state, like the plain
    # postcondition, and may reference ``old`` values. ``handle`` collected the
    # postcondition's old values into ``it.olds`` before the handler ran, but
    # ``cases`` is only known here (it was pre-scanned by ``conProc``), so merge
    # the cases' old values in now -- before the var->let rewrite below, so they
    # are deep-copied too.
    if it.cases.len > 0:
      let caseOldSrc = newStmtList()
      for (g, e) in it.cases:
        caseOldSrc.add g
        for c in e: caseOldSrc.add c
      let caseOlds = getOldValues(caseOldSrc) # nnkVarSection or nil
      if caseOlds != nil and caseOlds.len > 0:
        if it.olds == nil or it.olds.kind != nnkVarSection:
          it.olds = caseOlds.reduceOldValues
        else:
          for section in caseOlds: it.olds.add section
          it.olds = it.olds.reduceOldValues

    if it.olds != nil:
      if it.olds.kind == nnkVarSection:
        let new_olds = newNimNode(nnkLetSection)
        for i, section in it.olds:
          # `var name: type(impl)` --> `let name = impl`
          let name = section[0]
          let type_src = section[1][1]
          let impl = getAst(systemDeepCopy(type_src))
          let new_section = newIdentDefs(name, newEmptyNode(), impl)
          new_olds.add new_section
        it.olds = new_olds

    # Type invariants: derive entry/exit condition lists from the signature.
    # ``invs`` and ``thisNode`` are captured from the enclosing proc scope.
    if invs.len == 0:
      return
    var fp: NimNode = nil
    for c in thisNode.children:
      if c.kind == nnkFormalParams:
        fp = c
        break
    if fp == nil:
      return

    # Return type ``T`` -> exit check on ``result`` (covers constructors).
    if fp[0].kind in {nnkIdent, nnkSym} and ($fp[0]) in invs:
      let ti = invs[($fp[0])]
      if it.typeInvExit == nil: it.typeInvExit = newStmtList()
      it.typeInvExit.add rewriteFields(ti.body, ident"result", ti.fields)

    # Parameters: ``var T`` -> entry + exit; ``T`` value -> entry only.
    for i in 1 ..< fp.len:
      let defs = fp[i]
      if defs.kind != nnkIdentDefs: continue
      if defs.len < 3: continue
      let typeNode = defs[defs.len - 2]
      let isVar = typeNode.kind == nnkVarTy
      let baseType = if isVar: typeNode[0] else: typeNode
      # Skip non-ident types (e.g. ``seq[int]``, generics): they can never
      # match a plain-object type invariant, and ``$`` on such a node
      # (nnkBracketExpr etc.) is not supported by ``macros.`` $``.
      if baseType.kind notin {nnkIdent, nnkSym}: continue
      let typeName = $baseType
      if typeName notin invs: continue
      let ti = invs[typeName]
      for j in 0 ..< defs.len - 2:
        let name0 = defs[j]
        if name0.kind notin {nnkIdent, nnkSym}: continue
        if it.typeInvEntry == nil: it.typeInvEntry = newStmtList()
        it.typeInvEntry.add rewriteFields(ti.body, name0, ti.fields)
        if isVar:
          if it.typeInvExit == nil: it.typeInvExit = newStmtList()
          it.typeInvExit.add rewriteFields(ti.body, name0, ti.fields)
