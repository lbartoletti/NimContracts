
#
# Iterators
#
proc return2breakHelper(code: NimNode): NimNode =
  result = code
  if result.kind == nnkReturnStmt:
    if result[0].kind == nnkEmpty:
      result = newNimNode(nnkBreakStmt).add(ident(keyImpl))
    else:
      result = newStmtList(
        newAssignment(ident"result", result[0][1]),
        newNimNode(nnkBreakStmt).add(ident(keyImpl))
      )
  else:
    for i in 0 ..< result.len:
      result[i] = return2breakHelper(result[i])

proc return2break(code: NimNode): NimNode =
  ## Wrap into 'block body' and adapt 'return' statements.
  result = newNimNode(nnkBlockStmt).
    add(ident(keyImpl)).
    add(return2breakHelper(code))

proc yieldedVar(code: NimNode): NimNode =
  ## Add 'yielded' variable declaration to iterator.
  result = newNimNode(nnkVarSection).
    add(newNimNode(nnkIdentDefs).
      add(ident"yielded").
      add(code.findChild(it.kind == nnkFormalParams)[0]).
      add(newEmptyNode())
    )

proc yield2yielded(code, conds, binds: NimNode): NimNode =
  ## Add 'yielded' variable to the iterator's 'body',
  ## it works similar to 'result' in procs: contains the yielded value.
  result = code

  if result.kind == nnkYieldStmt:
    result = newStmtList(
      newAssignment(ident"yielded", result[0]),
      conds,  # invariant conditions
      binds,  # binds variables for the next iteration
      result)
  else:
    for i in 0 ..< result.len:
      result[i] = yield2yielded(result[i], conds, binds)

proc iteratorContract(this: NimNode): NimNode =
  ## Handles contracts for iterators.
  ##
  ## The body is wrapped in ``block key_impl:`` (so ``return`` becomes
  ## ``break key_impl``). Per-yield, we inject: capture of the yielded value
  ## into ``yielded``, the invariant check, the old-values update and the
  ## bounded-flag update. All declarations (``yielded``, ``boundedYet``, old
  ## values) live at the top of the block body -- never appended to the
  ## ``nnkBlockStmt`` node itself (which only accepts label + body).
  contextHandle(this, @ContractKeywordsIter) do (it: Context):
    it.impl = return2break(it.impl)
    var decls = newStmtList(this.yieldedVar)
    var binds = newStmtList()
    if it.inv != nil:
      let oldValuesDecl = getOldValues(it.inv).reduceOldValues
      let boundedFlag = boundedFlagDecl()
      let flagSym = boundedFlag.getFlagSym
      let counterDecl = iterCounterDecl()
      let counterSym = counterDecl.getCounterSym
      let invariant = contractInstance(
        ident(LoopInvariantDefect.name), it.inv,
        counterCtxMsg(counterSym)).
        markBoundageDependent(flagSym)
      decls.add boundedFlag
      decls.add counterDecl
      # Increment the counter before the invariant check on each yield, so a
      # violation reports the yield it occurred on.
      let conds = newStmtList(incCounter(counterSym), invariant)
      if oldValuesDecl.kind != nnkEmpty:
        decls.add oldValuesDecl
        binds.add updateOldValues(oldValuesDecl)
      binds.add updateFlag(flagSym)
      it.impl = yield2yielded(it.impl, conds, binds)
    else:
      it.impl = yield2yielded(it.impl, newEmptyNode(), newEmptyNode())
    # Insert declarations at the start of the block body (it.impl[1]),
    # not as extra children of the nnkBlockStmt node.
    let body = it.impl[1]
    it.impl[1] = newStmtList()
    for d in decls:
      it.impl[1].add d
    it.impl[1].add body

