#
# Frame conditions (v1: ``modifies:``)
#
# SPARK's frame contracts (``Global``/``Depends``) restrict what a subprogram may
# read or write. NimContracts v1 implements the *write* frame only: a
# ``modifies:`` clause lists the global variables a routine may assign, and the
# macro verifies -- at compile time -- that the body assigns no other global.
# This is sound: only a variable can be assigned, and a variable that is neither
# a parameter, a local nor ``result`` is necessarily an outer/global variable.
#
# The *read* frame (``reads:``) is **deferred**: a referenced ident could be a
# global, a routine, a type, a const or an enum; a macro on ``untyped`` AST has
# no symbol resolution to tell them apart, so a read check would flag ``len``,
# ``echo`` etc. as unlisted reads (false positives). It needs semantic info that
# is not available here; tracked as future work.
#
# The check is opt-in: a routine with no ``modifies:`` clause is unchecked
# (backward compatible -- existing code never declared a frame). Calls are not
# flow-analyzed in v1: a call may mutate a global not listed in ``modifies:``
# and the frame will not catch it. To fully bound effects the callee must itself
# be contracted (contract composition is future). Documented limitation.
#

proc isFrameCall(n: NimNode; kw: string): bool =
  ## Whether ``n`` is a ``<kw>: <StmtList>`` clause (same shape as
  ## ``invariant(T):``/``throw(E):``): ``Call[Ident kw, StmtList[...]]``.
  if n.kind != nnkCall: return false
  if n.len != 2: return false
  if n[0].kind notin {nnkIdent, nnkSym}: return false
  if ($n[0]) != kw: return false
  if n[1].kind != nnkStmtList: return false
  result = true

proc isModifiesCall(n: NimNode): bool = n.isFrameCall("modifies")

proc rootIdentOf(n: NimNode): string =
  ## The root variable name of an lvalue: ``g``, ``g.f``, ``g[i]``, ``g[]`` all
  ## reduce to ``g``. Returns ``""`` for expressions with no clear ident root
  ## (then skipped -- never flagged, to avoid false positives).
  if n == nil: return ""
  case n.kind
  of nnkIdent: result = $n
  of nnkSym: result = n.strVal
  of nnkDotExpr, nnkBracketExpr, nnkDerefExpr, nnkHiddenDeref,
     nnkAddr, nnkHiddenAddr:
    if n.len > 0: result = rootIdentOf(n[0]) else: result = ""
  else: result = ""

proc collectModifies(code: NimNode): seq[string] =
  ## Root names listed in a top-level ``modifies:`` clause of a routine body
  ## (empty if none). Used by ``conProc`` before ``contextHandle``: ``modifies``
  ## is not a section keyword, so it must be consumed before ``checkContractual``.
  result = @[]
  let stmts = blockStatements(code)
  if stmts == nil: return
  for child in stmts.children:
    if child.isModifiesCall:
      for e in child[1].children:
        let r = e.rootIdentOf
        if r.len > 0: result.add r

proc stripFrameClause(code: NimNode; kw: string) =
  ## Remove a top-level ``<kw>:`` clause from a routine body in place (consumed
  ## by ``collectModifies``; must not reach the output -- ``modifies`` is not a
  ## defined routine outside the macro, and ``checkContractual`` would reject it
  ## as an unknown section).
  let stmts = blockStatements(code)
  if stmts == nil: return
  var i = 0
  while i < stmts.len:
    if stmts[i].isFrameCall(kw): stmts.del(i) else: i += 1

proc stripModifies(code: NimNode) = code.stripFrameClause("modifies")

proc collectLocalNames(n: NimNode; names: var Table[string, bool]) =
  ## Over-approximate the set of names bound in the body (locals, loop vars,
  ## tuple unpacking) so writes to them are never flagged as global writes.
  ## Over-collecting only risks false negatives (a global shadowed by a nested
  ## local), never false positives. Parameters and ``result`` are added by the
  ## caller. Nested routine definitions are not descended into (they own their
  ## own scope/frame).
  if n == nil: return
  case n.kind
  of nnkProcDef, nnkFuncDef, nnkConverterDef, nnkMethodDef, nnkIteratorDef,
     nnkTemplateDef, nnkMacroDef:
    return
  of nnkVarSection, nnkLetSection, nnkConstSection:
    for d in n.children:
      if d.kind == nnkIdentDefs and d.len >= 3:
        for i in 0 ..< d.len - 2:
          let nm = d[i]
          if nm.kind == nnkIdent: names[$nm] = true
          elif nm.kind == nnkSym: names[nm.strVal] = true
      elif d.kind == nnkVarTuple and d.len >= 3:
        for i in 0 ..< d.len - 2:
          let nm = d[i]
          if nm.kind == nnkIdent: names[$nm] = true
          elif nm.kind == nnkSym: names[nm.strVal] = true
  of nnkForStmt:
    # Binders are all children but the last two (iterable expr, body); each
    # is either a bare ident or a single ``nnkVarTuple`` (``for (a, b) in``).
    for i in 0 ..< n.len - 2:
      let binder = n[i]
      case binder.kind
      of nnkIdent: names[$binder] = true
      of nnkSym: names[binder.strVal] = true
      of nnkVarTuple:
        for j in 0 ..< binder.len - 1:
          let nm = binder[j]
          if nm.kind == nnkIdent: names[$nm] = true
          elif nm.kind == nnkSym: names[nm.strVal] = true
      else: discard
    collectLocalNames(n[n.len - 2], names)
    collectLocalNames(n[n.len - 1], names)
  else:
    for c in n.children:
      collectLocalNames(c, names)

proc isAugAsgnOp(op: string): bool =
  ## A Nim augmented-assignment operator (``+=`` etc., desugared to ``nnkInfix``).
  ## Follows Nim's own operator-precedence rule: an operator ending in ``=``
  ## is assignment-shaped UNLESS it starts with ``<``, ``>``, ``!``, ``=``,
  ## ``~`` or ``?`` (those get comparison/other fixed precedence instead --
  ## e.g. ``==``, ``!=``, ``<=``, ``>=``, and user-defined ones like ``~=``,
  ## a common "approximately equal" operator, which is a comparison, not a
  ## write).
  op.len > 1 and op.endsWith("=") and op[0] notin {'<', '>', '!', '=', '~', '?'}

proc checkWrites(n: NimNode; locals: Table[string, bool]; modSet: seq[string];
                 entName: string) =
  ## Walk the body and flag any assignment whose root is a global not in
  ## ``modSet`` (and not a parameter/local/``result``). Descends into control
  ## flow (if/while/for/try/blocks) but not into nested routine definitions.
  if n == nil: return
  case n.kind
  of nnkProcDef, nnkFuncDef, nnkConverterDef, nnkMethodDef, nnkIteratorDef,
     nnkTemplateDef, nnkMacroDef:
    return  # nested routine: own scope/frame
  of nnkAsgn, nnkFastAsgn:
    let r = n[0].rootIdentOf
    if r.len > 0 and r notin locals and r notin modSet:
      error("modifies: '" & entName & "' writes '" & r & "' but '" & r &
        "' is not listed in `modifies:` (and is not a parameter or local). " &
        "Add it to `modifies:` or make it a local.", n[0])
    checkWrites(n[1], locals, modSet, entName)
  of nnkInfix:
    if n[0].kind == nnkIdent and isAugAsgnOp($n[0]):
      let r = n[1].rootIdentOf
      if r.len > 0 and r notin locals and r notin modSet:
        error("modifies: '" & entName & "' writes '" & r & "' via '" & $n[0] &
          "' but '" & r & "' is not listed in `modifies:` (and is not a " &
          "parameter or local). Add it to `modifies:` or make it a local.", n[1])
    for c in n.children:
      checkWrites(c, locals, modSet, entName)
  else:
    for c in n.children:
      checkWrites(c, locals, modSet, entName)

proc checkModifies(code: NimNode; modSet: seq[string]) =
  ## Compile-time write-frame check for a routine that declared ``modifies:``.
  ## Walks the ``body:`` section; any assignment (``=`` or augmented ``+=`` etc.)
  ## whose root is a global not in ``modSet`` -- and not a parameter, local or
  ## ``result`` -- is a compile error. No-op when no ``modifies:`` clause was
  ## declared (opt-in).
  if modSet.len == 0: return
  let stmts = blockStatements(code)
  if stmts == nil: return
  let bodySec = stmts.findChild(it.kind == nnkCall and it[0].kind == nnkIdent and
                               ($it[0]) == "body" and it.len == 2)
  if bodySec == nil:
    error("modifies: '" & $code.name & "' declares modifies: but has no body: section", code)
  let body = bodySec[1]
  var locals = initTable[string, bool]()
  locals["result"] = true
  let fp = code.findChild(it.kind == nnkFormalParams)
  if fp != nil:
    for i in 1 ..< fp.len:
      let d = fp[i]
      if d.kind == nnkIdentDefs and d.len >= 3:
        for j in 0 ..< d.len - 2:
          let nm = d[j]
          if nm.kind == nnkIdent: locals[$nm] = true
          elif nm.kind == nnkSym: locals[nm.strVal] = true
  body.collectLocalNames(locals)
  let entName = $code.name
  body.checkWrites(locals, modSet, entName)