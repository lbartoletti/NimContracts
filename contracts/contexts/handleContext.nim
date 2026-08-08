# Forward declaration: ``wrapThrows`` is defined in ``handlers/conExc.nim``
# (included after this file via ``handlers``), but ``handle`` below calls it.
# Same module via textual inclusion, so a forward decl resolves the ordering.
proc wrapThrows(body: NimNode,
                throws: seq[(NimNode, NimNode)]): NimNode {.compileTime.}

# Forward declaration: ``buildCasesCheck`` is defined in ``handlers/conCases.nim``
# (included after this file via ``handlers``); ``handle`` builds the contract-cases
# exit check from ``ct.cases``. Same forward-decl pattern as ``wrapThrows``.
proc buildCasesCheck(casesClauses: seq[(NimNode,
    NimNode)]): NimNode {.compileTime.}

const ExprResultKinds = {
   nnkCall, nnkCommand, nnkConv, nnkCast, nnkHiddenStdConv, nnkHiddenSubConv,
   nnkChckRange, nnkInfix, nnkPrefix, nnkPostfix, nnkDotExpr, nnkBracketExpr,
   nnkPar, nnkTupleConstr, nnkObjConstr, nnkBracket, nnkCurly,
   nnkCurlyExpr, nnkIntLit, nnkFloatLit, nnkStrLit, nnkTripleStrLit,
   nnkRStrLit, nnkCharLit, nnkNilLit, nnkIdent, nnkSym, nnkClosedSymChoice,
   nnkOpenSymChoice, nnkLambda, nnkDo, nnkStmtListExpr}

proc explicitResultBody(impl: NimNode): NimNode {.compileTime.} =
  ## Work around a Nim JS-backend codegen bug: when a routine has a ``defer``
  ## that references ``result`` and an expression-style body, the JS backend
  ## does not assign the trailing expression to ``result`` before the ``defer``
  ## runs, so postconditions see ``result`` as the zero/default value (Nim
  ## issues #11354 / #19270). Since contracts emit postconditions via
  ## ``defer``, make the implicit result explicit: ``result = expr``. Only
  ## unambiguous expression node kinds are rewritten, so statements and
  ## already-explicit ``result =`` assignments are left untouched.
  ##
  ## ``ExprResultKinds`` is a syntactic guess: at this point the body is
  ## untyped AST, so a ``nnkCall``/``nnkDotExpr`` tail statement might be a
  ## void call used for its side effect (e.g. ``result.trim()`` mutating
  ## ``result`` in place) rather than a value-producing expression. Blindly
  ## emitting ``result = result.trim()`` fails to compile (void has no type
  ## to assign). Defer the decision to the generated code's own compile time
  ## with ``when compiles(...)``: assign only when the assignment itself
  ## type-checks, otherwise fall back to the bare statement — preserving
  ## both the JS-backend fix (bare ``result``, or a genuine value expression)
  ## and correctness for void tail calls.
  result = impl
  if impl.kind == nnkStmtList and impl.len > 0:
    let last = impl.len - 1
    if impl[last].kind in ExprResultKinds:
      let expr = impl[last]
      impl[last] = quote do:
        when compiles((result = `expr`)):
          result = `expr`
        else:
          `expr`
  elif impl.kind in ExprResultKinds:
    let expr = impl
    result = newStmtList(quote do:
      when compiles((result = `expr`)):
        result = `expr`
      else:
        `expr`)

proc declaredRaiseTypes(routine: NimNode): tuple[explicit: bool,
    types: seq[NimNode]] {.compileTime.} =
  ## Return the exception types from an explicit ``raises: [...]`` pragma.
  let pragmas = routine.findChild(it.kind == nnkPragma)
  if pragmas == nil:
    return
  for pragma in pragmas:
    if pragma.kind == nnkExprColonExpr and pragma.len == 2 and
        pragma[0].eqIdent("raises") and pragma[1].kind == nnkBracket:
      result.explicit = true
      for exceptionType in pragma[1]:
        result.types.add exceptionType.copyNimTree
      return

proc wrapWithRaisedFlag(body, flag, routine: NimNode): NimNode {.compileTime.} =
  ## Wrap ``body`` so an escaping exception marks the exit checks as skipped.
  ##
  ## The ``except`` branch sets the shared ``flag`` then re-raises the
  ## in-flight exception unchanged. The deferred exit checks (postcondition /
  ## type-invariant exit / contract-cases) read the same flag and skip when it
  ## is set, so a postcondition never observes a partially-initialised
  ## ``result`` and raise ``PostConditionDefect`` — which would mask the real
  ## exception (e.g. ``OverflowDefect`` / ``ValueError`` from a domain guard
  ## raised mid-body). On normal return (including early ``return``) the flag
  ## stays false and the exit checks run as before.
  ##
  ## ``func``-safe: ``try``/``except``/``raise`` carry no ``.noSideEffect``
  ## penalty (raising is not a side effect), unlike ``getCurrentException()``
  ## which is annotated ``.sideEffect`` and breaks ``func`` bodies. The whole
  ## wrapper is emitted only in debug (ghost-gated at the call site); in release
  ## the deferred checks are stripped, the flag is unused, and the wrapper is
  ## not generated — zero overhead.
  let bodyStmts = if body.kind == nnkStmtList: body else: newStmtList(body)
  let declared = routine.declaredRaiseTypes
  result = newTree(nnkTryStmt, bodyStmts)
  if declared.explicit:
    var catchesDefect = false
    for exceptionType in declared.types:
      catchesDefect = catchesDefect or exceptionType.eqIdent("Exception") or
        exceptionType.eqIdent("Defect")
      let exceptBody = newStmtList(
        newAssignment(flag, newLit(true)),
        newTree(nnkRaiseStmt, newNimNode(nnkEmpty)))
      result.add newTree(nnkExceptBranch, exceptionType, exceptBody)
    # Defects are outside Nim's tracked ``raises`` effect, but must still skip
    # deferred exit checks while unwinding so they cannot be masked.
    if not catchesDefect:
      let defectBody = newStmtList(
        newAssignment(flag, newLit(true)),
        newTree(nnkRaiseStmt, newNimNode(nnkEmpty)))
      result.add newTree(nnkExceptBranch, ident"Defect", defectBody)
  else:
    let exceptBody = newStmtList(
      newAssignment(flag, newLit(true)),
      newTree(nnkRaiseStmt, newNimNode(nnkEmpty)))
    result.add newTree(nnkExceptBranch, ident"Exception", exceptBody)

proc routineHasResult(ct: Context): bool =
  ## Whether the entity owns a ``result`` variable (proc/func/converter/method
  ## returning a non-void value). Iterators, templates and macros are
  ## excluded: they have no ``result`` even when their signature lists a type.
  if ct.typ notin {EntityType.Procedure, EntityType.Method,
                   EntityType.Converter}:
    return false
  let fp = ct.tail.findChild(it.kind == nnkFormalParams)
  if fp == nil: return false
  let rt = fp[0]
  result = rt.kind != nnkEmpty and
           not (rt.kind == nnkIdent and rt.strVal == "void")

proc handle(ct: Context, handler: proc(ct: Context) {.closure.}): NimNode =
  ct.explainContractBefore()

  ghost do:
    # Prepare old values before running the handler so that the handler
    # (e.g. ``conProc``) can rewrite the ``var `x`: type(x)`` declaration
    # into ``let `x` = deepCopy(x)``. Without this, the old value was
    # declared but never assigned, so postconditions saw the zero/default
    # value and broke even for correct routines (every memory manager).
    if ct.post != nil:
      ct.olds = getOldValues(ct.post).reduceOldValues
  do:
    discard

  ct.handler() # notice invariant MUST be included in impl!

  result = newStmtList(ct.head)
  let docs = ct.genDocs()

  # Shared "body raised" flag for the deferred exit checks. Allocated only
  # when at least one exit check exists (postcondition / contract-cases /
  # type-invariant exit); stays ``nil`` otherwise and in release (ghost
  # strips the exit checks, so the flag and the body wrapper are not emitted
  # either). Threaded through both the deferred checks (read here) and the
  # body wrapper (set in the declaration block below).
  var raisedFlag: NimNode = nil

  ghost do:
    if ct.pre != nil:
      ct.pre = contractInstance(
        ident(PreConditionDefect.name), ct.pre)

    let hasExitCheck = ct.post != nil or ct.cases.len > 0 or
                       ct.typeInvExit != nil
    if hasExitCheck:
      # Declare ``var contractRaised = false`` once, before the defers, so all
      # exit checks share it.
      raisedFlag = genSym(nskVar, "contractRaised")
      result.add newVarStmt(raisedFlag, newLit(false))

    if ct.post != nil or ct.cases.len > 0:
      # The exit check (deferred) bundles the plain postcondition and the
      # contract-cases check. Both run at scope exit, where
      # ``result``, parameters and captured ``old`` values are in scope.
      let exitBody = newStmtList()
      if ct.post != nil:
        let postCondNode = contractInstance(
          ident(PostConditionDefect.name), ct.post)
        if postCondNode != nil:
          exitBody.add postCondNode
      if ct.cases.len > 0:
        exitBody.add buildCasesCheck(ct.cases)
      # Postconditions / contract-cases describe behaviour on *normal*
      # return. Nim's ``defer`` also runs during exception unwinding, which
      # would let the deferred check observe a partially-initialised
      # ``result`` (the body raised before assigning it) and raise
      # ``PostConditionDefect`` — masking the real exception (e.g.
      # ``OverflowDefect`` / ``ValueError`` from a domain guard). Guard the
      # whole exit check with ``if not contractRaised:`` so it is skipped
      # while an exception is in flight; the in-flight exception then
      # propagates unmasked. The flag is set by the body wrapper
      # (``wrapWithRaisedFlag``) in the declaration block below. The entire
      # defer is ghost-stripped in release, so no overhead there.
      let guardedExit = newIfStmt((newCall(ident"not", raisedFlag), exitBody))
      ct.post = newTree(nnkDefer, guardedExit)

    if ct.typeInvEntry != nil:
      ct.typeInvEntry = contractInstance(
        ident(InvariantDefect.name), ct.typeInvEntry)

    if ct.typeInvExit != nil:
      let typeInvExitNode = contractInstance(
        ident(InvariantDefect.name), ct.typeInvExit)
      # Same exception-unwind guard as the postcondition exit check: a type
      # invariant exit check must not fire (and mask the real exception)
      # while an exception is propagating through the deferred scope.
      let guardedInvExit = newIfStmt(
        (newCall(ident"not", raisedFlag), typeInvExitNode))
      ct.typeInvExit = newTree(nnkDefer, guardedInvExit)

    if ct.olds != nil:
      result.add ct.olds

    if ct.pre != nil:
      result.add ct.pre

    if ct.typeInvEntry != nil:
      result.add ct.typeInvEntry

    if ct.post != nil: # using defer
      result.add ct.post

    if ct.typeInvExit != nil: # using defer
      result.add ct.typeInvExit
  do:
    if ct.olds != nil:
      result.add ct.olds

  # add generated docs and generate it in the code
  if ct.kind != EntityKind.blocklike:
    ct.docsNode.add2docs(docs)

  let stmtsIdx = ct.tail.findChildIdx(it.kind == nnkStmtList)
  ct.tail[stmtsIdx] = findContract(ct.impl)

  if ct.kind == EntityKind.declaration:
    var tmp = ct.tail[stmtsIdx]
    # Postconditions and type-invariant exit checks run via `defer`; on the
    # JS backend a `defer` that references `result` combined with an
    # expression body leaves `result` unassigned (Nim #11354/#19270). Make
    # the implicit result explicit so the deferred checks see the real return
    # value on every backend. Triggered by either a postcondition or a
    # type-invariant exit check on ``result`` (return type ``T``).
    # Exception contracts also wrap the body in a ``try/except``;
    # the same result-assignment hazard applies, so a ``throw`` clause on a
    # value-returning routine with an expression body triggers this too.
    if (ct.post != nil or ct.typeInvExit != nil or ct.throws.len > 0) and
        ct.routineHasResult:
      tmp = explicitResultBody(tmp)
    # Exception contracts: wrap the body in a ``try/except`` with
    # one branch per ``throw(E): cond``. Ghost-gated so it compiles away in
    # release (no try/except overhead; the clauses were already stripped).
    # The exit-check flag wrapper (``wrapWithRaisedFlag``) is applied here too:
    # it must wrap the (possibly throw-wrapped) body so the ``except`` sets the
    # flag before the in-flight exception propagates to the deferred checks.
    # Only emitted when an exit check exists (``raisedFlag != nil``); in
    # release the flag is ``nil`` and nothing is generated.
    ghost do:
      if ct.throws.len > 0:
        tmp = wrapThrows(tmp, ct.throws)
      if raisedFlag != nil:
        tmp = wrapWithRaisedFlag(tmp, raisedFlag, ct.tail)
    do:
      discard
    # Place the doc comment as the first child of the routine body so that
    # ``nim doc`` recognises it as the symbol documentation. Nesting it
    # inside ``result`` (a nested stmtList) hides it from the doc generator
    # (issue #20: doc comment lost when a ``body:`` section is present).
    if ct.docsNode.strVal != "":
      ct.tail[stmtsIdx] = newStmtList(ct.docsNode, result, tmp)
    else:
      ct.tail[stmtsIdx] = newStmtList(result, tmp)
    result = ct.tail
  else:
    if ct.kind != EntityKind.blocklike:
      result.docs2body(ct.docsNode)
    result.add ct.tail

    if ct.kind == EntityKind.blocklike:
      # for `defer` to work properly:
      result = newBlockStmt(result)

  ct.final = result
  ct.explainContractAfter()

proc contextHandle(code: NimNode,
                   sections: openArray[Keyword],
                   handler: proc(ct: Context) {.closure.}): NimNode =
  ## Create context and handle it.
  let ct = newContext(code, sections)
  if ct == nil:
    result = code
  else:
    result = ct.handle(handler)
