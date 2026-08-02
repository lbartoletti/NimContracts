#
# Contract assert-like checks making
#
proc strConcat(a, b: NimNode): NimNode {.compileTime.} =
  ## ``a & b`` as an infix node (resolves to the string ``&`` at the call
  ## site, which is available without an explicit ``strutils`` import).
  newNimNode(nnkInfix).add(ident"&", a, b)

proc isComparisonInfix(n: NimNode): bool {.compileTime.} =
  ## Whether ``n`` is a binary comparison (``==``, ``!=``, ``<``, ``<=``,
  ## ``>``, ``>=``, ``in``, ``notin``, ``is``, ``isnot``, ``of``). Used to
  ## decide whether operand values can be shown unambiguously in the defect
  ## message. ``and``/``or`` and other shapes are intentionally excluded: the
  ## failing side of an ``and`` is unknown, so values would mislead.
  if n.kind != nnkInfix: return false
  if n[0].kind notin {nnkIdent, nnkSym}: return false
  const ops = ["==", "!=", "<", "<=", ">", ">=", "in", "notin", "is", "isnot",
    "of"]
  result = ($n[0]).normalize in ops

proc isValueComparisonInfix(n: NimNode): bool {.compileTime.} =
  ## Like ``isComparisonInfix``, but restricted to the subset whose operands
  ## are runtime values safe to bind to a ``let`` (used to decide whether to
  ## take the evaluate-once bound path in ``contractInstance``): excludes
  ## ``is``/``isnot``/``of``, whose right-hand side is a type expression, not
  ## a value (``let x = SomeType`` does not compile).
  n.isComparisonInfix and ($n[0]).normalize notin ["is", "isnot", "of"]

proc unwrapPar(n: NimNode): NimNode {.compileTime.} =
  ## Peel a single parenthesisation: ``(a < b)`` -> ``a < b``.
  result = n
  if result.kind == nnkPar and result.len == 1:
    result = result[0]

proc dollarWhen(x: NimNode): NimNode {.compileTime.} =
  ## ``when compiles($x): $x else: "<no $>"`` as a value expression. Lets a
  ## contract show the runtime value of an operand when its type has a ``$``,
  ## and fall back to ``"<no $"`` otherwise — so types without a ``$`` do not
  ## break the contract's compilation.
  let dollarX = newNimNode(nnkPrefix).add(ident"$", x)
  result = newNimNode(nnkWhenStmt).add(
    newNimNode(nnkElifBranch).add(newCall(ident"compiles", dollarX), dollarX),
    newNimNode(nnkElse).add(newStrLitNode("<no $>")))

proc operandName(x: NimNode): NimNode {.compileTime.} =
  ## A string literal of the operand's source text (``$x.toStrLit``), with
  ## newlines flattened so the message stays on one line.
  newLit(($x.toStrLit).unindent(60).replace("\n", " "))

proc valuesMsg(cond: NimNode): NimNode {.compileTime.} =
  ## Runtime string of the operands' values for a top-level comparison, else
  ## an empty string literal. Appended to the defect message so a violated
  ## ``result == `x` + 1`` reports e.g. `` [result=5, `x` + 1=6]``. Each
  ## operand's ``$`` is guarded by ``compiles`` (see ``dollarWhen``).
  let n = unwrapPar(cond)
  if not n.isComparisonInfix:
    return newStrLitNode("")
  let lhs = n[1]
  let rhs = n[2]
  let parts = [
    newStrLitNode(" ["), operandName(lhs), newStrLitNode("="), dollarWhen(lhs),
    newStrLitNode(", "), operandName(rhs), newStrLitNode("="), dollarWhen(rhs),
    newStrLitNode("]")]
  result = parts[0]
  for i in 1 ..< parts.len:
    result = strConcat(result, parts[i])

proc boundValuesMsg(lhsSrc, rhsSrc, lhsSym, rhsSym: NimNode): NimNode {.compileTime.} =
  ## Like ``valuesMsg``, but for a comparison whose operands were already
  ## evaluated once by the caller and bound to ``lhsSym``/``rhsSym``:
  ## ``lhsSrc``/``rhsSrc`` supply the operands' source text (via
  ## ``operandName``), while the bound symbols supply the runtime value shown
  ## (via ``dollarWhen``) -- so the message reports exactly the value that was
  ## checked, without re-running a possibly-impure operand expression.
  let parts = [
    newStrLitNode(" ["), operandName(lhsSrc), newStrLitNode("="), dollarWhen(lhsSym),
    newStrLitNode(", "), operandName(rhsSrc), newStrLitNode("="), dollarWhen(rhsSym),
    newStrLitNode("]")]
  result = parts[0]
  for i in 1 ..< parts.len:
    result = strConcat(result, parts[i])

proc buildRaiseStmt(exceptionName: NimNode, baseStr: string,
                     valuesPart, ctxMsg: NimNode): NimNode {.compileTime.} =
  ## ``raise newException(exceptionName, baseStr & valuesPart & ctxMsg)``.
  var msg = strConcat(newLit(baseStr), valuesPart)
  if ctxMsg != nil:
    msg = strConcat(msg, ctxMsg)
  result = newNimNode(nnkRaiseStmt).add(
    newCall(ident"newException", exceptionName, msg))

proc iterCounterDecl(): NimNode {.compileTime.} =
  ## ``var contractIterN = 0`` declaration (gensym). The iteration counter is
  ## incremented once per loop iteration / iterator yield and shown in the
  ## defect message of a violated loop/iterator invariant (issue #14
  ## "context"): no DbC language has a dedicated keyword for this, so it is
  ## instrumented automatically.
  let sym = genSym(nskVar, "contractIterN")
  template decl(sym) =
    var sym = 0
  result = getAst(decl(sym))
  if result.kind == nnkStmtList:  # parse difference between Nim stable/devel
    result = result[0]

proc getCounterSym(decl: NimNode): NimNode =
  ## Extracts the counter symbol from its ``var`` declaration.
  decl.expectKind(nnkVarSection)
  decl[0][0].expectKind({nnkIdent, nnkSym})
  result = decl[0][0]

proc incCounter(sym: NimNode): NimNode {.compileTime.} =
  ## ``inc(sym)`` — increment the iteration counter by one.
  result = newCall(ident"inc", sym)

proc counterCtxMsg(sym: NimNode): NimNode {.compileTime.} =
  ## ``" (iteration=" & $sym & ")"`` — the runtime context string appended to
  ## a violated invariant's defect message.
  result = strConcat(newStrLitNode(" (iteration="),
    strConcat(newNimNode(nnkPrefix).add(ident"$", sym), newStrLitNode(")")))

proc buildProveTriage(newCond, sig, staticMsgLit: NimNode): NimNode {.compileTime.} =
   ## Const-fold proof triage for one condition. Emits:
   ##
   ## .. code-block:: nim
   ##   when compiles(foldToBool(newCond)):
   ##     when not foldToBool(newCond):           # constant & false
   ##       static: doAssert(false, "<provably false ...>")
   ##     # constant & true: nothing -- proven, runtime check dropped
   ##   else:                                      # non-constant
   ##     if not(newCond): raise                    # runtime check
   ##
   ## ``compiles(foldToBool(newCond))`` is true iff Nim can constant-fold the
   ## condition; ``foldToBool`` then reads the folded value back. The triage is
   ## emitted inside the assertion-lived (ghost) check, so it is active in
   ## debug and compiles away in release like every other contract. Gated by
   ## ``-d:contractsProve`` (see ``contractInstance``).
   let foldCall = newCall(bindSym("foldToBool"), newCond)
   let notFold = newNimNode(nnkPrefix).add(ident"not",
      newCall(bindSym("foldToBool"), newCond))
   let staticErr = newNimNode(nnkStaticStmt).add(
      newCall(ident"doAssert", newLit(false), staticMsgLit))
   let innerWhen = newNimNode(nnkWhenStmt).add(
      newNimNode(nnkElifBranch).add(notFold, staticErr))
   let runtimeIf = newNimNode(nnkIfStmt).add(
      newNimNode(nnkElifBranch).add(newCond.prefix("not"), sig))
   result = newNimNode(nnkWhenStmt).add(
      newNimNode(nnkElifBranch).add(newCall(ident"compiles", foldCall),
         innerWhen),
      newNimNode(nnkElse).add(runtimeIf))

proc contractInstance(exceptionName, code: NimNode,
                       ctxMsg: NimNode = nil): NimNode =
   ## Makes a list of simple assert-like contracts. ``ctxMsg`` is an optional
   ## runtime string expression appended to each defect message (used by
   ## loop/iterator invariants to show the iteration count); ``nil`` for
   ## proc pre/post and ``promise`` (they run once, no iteration context).
   ##
   ## When ``-d:contractsProve`` is set, each condition is wrapped in
   ## a const-fold triage (``buildProveTriage``) -- provably-true constant
   ## conditions are dropped, provably-false ones are a compile error, and
   ## non-constant ones keep the runtime check. When off (default), the plain
   ## ``if not(cond): raise`` chain is emitted as before.
   if (code.len == 0):
      result = nil
   else:
      let prove = defined(contractsProve)
      result = if prove: newStmtList() else: newNimNode(nnkIfStmt)

      for cond in code:
         let newCond = cond.oldValToIdent
         let srcStr = ($cond.toStrLit).unindent(60).replace("\n", " ")
         let baseStr = ContractViolatedStr % [srcStr, cond.lineinfo]
         # The defect message is the base text plus the runtime values of the
         # operands (issue #14): ``broke '...' at ... [lhs=<v>, rhs=<v>]``,
         # plus the optional context (iteration count) when provided.

         # default 'true' in if-s and when-s
         if (cond.kind == nnkIfStmt or
             cond.kind == nnkWhenStmt) and
             cond[^1].kind != nnkElse:
            cond.add(
               newNimNode(nnkElse).
                  add(newLit(true)))

         if prove:
            let sig = buildRaiseStmt(exceptionName, baseStr, valuesMsg(newCond), ctxMsg)
            result.add buildProveTriage(newCond, sig,
               newLit("provably false contract: " & srcStr))
         else:
            let unwrapped = newCond.unwrapPar
            if unwrapped.isValueComparisonInfix:
               # Bind each operand to a fresh 'let' and reuse the bound value
               # for both the check and the defect message, instead of
               # splicing the operand's source expression twice: otherwise an
               # impure operand (e.g. a call) runs twice, and the reported
               # value can differ from the one actually checked.
               let lhsSrc = unwrapped[1]
               let rhsSrc = unwrapped[2]
               let lhsSym = genSym(nskLet, "lhsVal")
               let rhsSym = genSym(nskLet, "rhsVal")
               let boundCond = newNimNode(nnkInfix).add(
                  unwrapped[0].copyNimTree, lhsSym, rhsSym)
               let sig = buildRaiseStmt(exceptionName, baseStr,
                  boundValuesMsg(lhsSrc, rhsSrc, lhsSym, rhsSym), ctxMsg)
               let checkIf = newIfStmt((boundCond.prefix("not"), sig))
               let blockBody = newStmtList(
                  newLetStmt(lhsSym, lhsSrc),
                  newLetStmt(rhsSym, rhsSrc),
                  checkIf,
                  newLit(false))
               let blockExpr = newNimNode(nnkBlockStmt).
                  add(newEmptyNode(), blockBody)
               result.
                  add(newNimNode(nnkElifBranch).
                     add(blockExpr).
                     add(newNimNode(nnkDiscardStmt).add(newEmptyNode())))
            else:
               let sig = buildRaiseStmt(exceptionName, baseStr, valuesMsg(newCond), ctxMsg)
               result.
                  add(newNimNode(nnkElifBranch).
                     add(newCond.prefix("not")).
                     add(sig))

macro contractInstanceMacro(exceptionName, code: untyped): untyped =
   ghost:
      result = contractInstance(exceptionName, code)